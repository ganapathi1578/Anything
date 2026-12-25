"""Centralized persistent SQLite API usage and budget ledger.

Uses atomic `BEGIN IMMEDIATE` SQLite transactions so concurrent requests can
never overshoot the ₹60 development ceiling or any per-product allocation.
"""

from __future__ import annotations

import json
import sqlite3
import uuid
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from app.budget.pricing import (
    SarvamProduct,
    UsageMetrics,
    apply_safety_margin,
    compute_base_cost_inr,
    get_product_cap_inr,
)
from app.config import Settings


class BudgetExceededError(RuntimeError):
    """Raised when a paid call would exceed total or per-product budget caps."""


class LiveCallsDisabledError(RuntimeError):
    """Raised when live Sarvam calls are not explicitly enabled or budget paused."""


@dataclass(frozen=True)
class BudgetReservation:
    reservation_id: str
    product: SarvamProduct
    reserved_inr: float


class BudgetLedger:
    """SQLite-backed atomic budget tracker and response cache."""

    def __init__(self, db_path: Path, settings: Settings) -> None:
        self._db_path = db_path
        self._settings = settings
        self._db_path.parent.mkdir(parents=True, exist_ok=True)
        self._init_schema()

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(str(self._db_path), timeout=10.0, isolation_level=None)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL;")
        conn.execute("PRAGMA busy_timeout=5000;")
        return conn

    def _init_schema(self) -> None:
        with self._connect() as conn:
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS api_usage_ledger (
                    id TEXT PRIMARY KEY,
                    product TEXT NOT NULL,
                    model TEXT NOT NULL,
                    operation TEXT NOT NULL,
                    status TEXT NOT NULL, -- reserved | settled | uncertain | released | failed
                    reserved_inr REAL NOT NULL DEFAULT 0.0,
                    base_cost_inr REAL NOT NULL DEFAULT 0.0,
                    effective_cost_inr REAL NOT NULL DEFAULT 0.0,
                    input_tokens INTEGER NOT NULL DEFAULT 0,
                    cached_input_tokens INTEGER NOT NULL DEFAULT 0,
                    output_tokens INTEGER NOT NULL DEFAULT 0,
                    reasoning_tokens INTEGER NOT NULL DEFAULT 0,
                    audio_seconds REAL NOT NULL DEFAULT 0.0,
                    document_pages INTEGER NOT NULL DEFAULT 0,
                    characters INTEGER NOT NULL DEFAULT 0,
                    provider_request_id TEXT,
                    error_summary TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                """
            )
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS budget_reconciliations (
                    id TEXT PRIMARY KEY,
                    dashboard_spent_inr REAL NOT NULL,
                    ledger_spent_inr REAL NOT NULL,
                    delta_inr REAL NOT NULL,
                    notes TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL
                );
                """
            )
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS response_cache (
                    cache_key TEXT PRIMARY KEY,
                    product TEXT NOT NULL,
                    model TEXT NOT NULL,
                    response_json TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );
                """
            )
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS ledger_state (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
                """
            )

    def _now(self) -> str:
        return datetime.now(UTC).isoformat()

    def _is_paused(self, conn: sqlite3.Connection) -> bool:
        row = conn.execute(
            "SELECT value FROM ledger_state WHERE key = 'paid_calls_paused'"
        ).fetchone()
        return row is not None and row["value"] == "true"

    def set_paused(self, paused: bool) -> None:
        with self._connect() as conn:
            conn.execute(
                "INSERT OR REPLACE INTO ledger_state (key, value) VALUES ('paid_calls_paused', ?)",
                ("true" if paused else "false",),
            )

    def reserve(
        self,
        *,
        product: SarvamProduct,
        model: str,
        operation: str,
        estimated_metrics: UsageMetrics,
        request_id: str | None = None,
    ) -> BudgetReservation:
        """Atomically reserve worst-case estimated budget BEFORE any billable call."""
        estimated_base = compute_base_cost_inr(product, estimated_metrics, self._settings)
        reserved_inr = apply_safety_margin(estimated_base, self._settings)
        product_cap = get_product_cap_inr(product, self._settings)
        dev_ceiling = self._settings.dev_budget_ceiling_inr
        reservation_id = request_id or str(uuid.uuid4())
        now = self._now()

        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE;")
            if self._is_paused(conn):
                raise LiveCallsDisabledError(
                    "Paid Sarvam calls are paused until explicitly re-enabled."
                )

            # Sum settled, uncertain (worst-case kept!), and active reservations.
            active_statuses = "('reserved', 'settled', 'uncertain')"
            total_committed = conn.execute(
                f"""
                SELECT COALESCE(SUM(
                    CASE WHEN status = 'reserved' THEN reserved_inr ELSE effective_cost_inr END
                ), 0.0) AS total
                FROM api_usage_ledger
                WHERE status IN {active_statuses}
                """
            ).fetchone()["total"]

            product_committed = conn.execute(
                f"""
                SELECT COALESCE(SUM(
                    CASE WHEN status = 'reserved' THEN reserved_inr ELSE effective_cost_inr END
                ), 0.0) AS total
                FROM api_usage_ledger
                WHERE product = ? AND status IN {active_statuses}
                """,
                (product.value,),
            ).fetchone()["total"]

            # Also honor latest dashboard reconciliation floor if higher than ledger.
            recon = conn.execute(
                """
                SELECT dashboard_spent_inr FROM budget_reconciliations
                ORDER BY created_at DESC LIMIT 1
                """
            ).fetchone()
            effective_total = max(
                float(total_committed),
                float(recon["dashboard_spent_inr"]) if recon else 0.0,
            )

            if effective_total + reserved_inr > dev_ceiling:
                conn.execute("ROLLBACK;")
                raise BudgetExceededError(
                    f"Development ceiling ₹{dev_ceiling:.2f} reached "
                    f"(committed ₹{effective_total:.4f}, requested ₹{reserved_inr:.4f})."
                )

            if float(product_committed) + reserved_inr > product_cap:
                conn.execute("ROLLBACK;")
                raise BudgetExceededError(
                    f"Product cap for {product.value} (₹{product_cap:.2f}) reached "
                    f"(committed ₹{product_committed:.4f}, requested ₹{reserved_inr:.4f})."
                )

            conn.execute(
                """
                INSERT INTO api_usage_ledger (
                    id, product, model, operation, status, reserved_inr,
                    input_tokens, cached_input_tokens, output_tokens, reasoning_tokens,
                    audio_seconds, document_pages, characters, created_at, updated_at
                ) VALUES (?, ?, ?, ?, 'reserved', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    reservation_id,
                    product.value,
                    model,
                    operation,
                    reserved_inr,
                    estimated_metrics.input_tokens,
                    estimated_metrics.cached_input_tokens,
                    estimated_metrics.output_tokens,
                    estimated_metrics.reasoning_tokens,
                    estimated_metrics.audio_seconds,
                    estimated_metrics.document_pages,
                    estimated_metrics.characters,
                    now,
                    now,
                ),
            )
            conn.execute("COMMIT;")
            return BudgetReservation(
                reservation_id=reservation_id,
                product=product,
                reserved_inr=reserved_inr,
            )
        except Exception:
            if conn.in_transaction:
                conn.execute("ROLLBACK;")
            raise
        finally:
            conn.close()

    def settle(
        self,
        reservation_id: str,
        *,
        product: SarvamProduct,
        actual_metrics: UsageMetrics,
        provider_request_id: str | None = None,
    ) -> float:
        """Finalize reservation with actual reported usage metrics."""
        base_cost = compute_base_cost_inr(product, actual_metrics, self._settings)
        effective_cost = apply_safety_margin(base_cost, self._settings)
        with self._connect() as conn:
            conn.execute(
                """
                UPDATE api_usage_ledger
                SET status = 'settled',
                    base_cost_inr = ?,
                    effective_cost_inr = ?,
                    input_tokens = ?,
                    cached_input_tokens = ?,
                    output_tokens = ?,
                    reasoning_tokens = ?,
                    audio_seconds = ?,
                    document_pages = ?,
                    characters = ?,
                    provider_request_id = ?,
                    updated_at = ?
                WHERE id = ?
                """,
                (
                    base_cost,
                    effective_cost,
                    actual_metrics.input_tokens,
                    actual_metrics.cached_input_tokens,
                    actual_metrics.output_tokens,
                    actual_metrics.reasoning_tokens,
                    actual_metrics.audio_seconds,
                    actual_metrics.document_pages,
                    actual_metrics.characters,
                    provider_request_id,
                    self._now(),
                    reservation_id,
                ),
            )
        return effective_cost

    def mark_uncertain(self, reservation_id: str, error_summary: str) -> None:
        """Keep reserved amount locked when completion status is unknown."""
        with self._connect() as conn:
            conn.execute(
                """
                UPDATE api_usage_ledger
                SET status = 'uncertain',
                    effective_cost_inr = reserved_inr,
                    error_summary = ?,
                    updated_at = ?
                WHERE id = ?
                """,
                (error_summary[:300], self._now(), reservation_id),
            )

    def release(self, reservation_id: str, error_summary: str) -> None:
        """Release reservation only when we know the provider did NOT bill (e.g. 401/402/400)."""
        with self._connect() as conn:
            conn.execute(
                """
                UPDATE api_usage_ledger
                SET status = 'released',
                    base_cost_inr = 0.0,
                    effective_cost_inr = 0.0,
                    error_summary = ?,
                    updated_at = ?
                WHERE id = ?
                """,
                (error_summary[:300], self._now(), reservation_id),
            )

    def reconcile(self, dashboard_spent_inr: float, notes: str = "") -> dict[str, Any]:
        """Record actual Sarvam dashboard spend to keep estimates honest."""
        summary = self.get_summary()
        ledger_spent = summary["total_effective_inr"]
        delta = round(dashboard_spent_inr - ledger_spent, 6)
        now = self._now()
        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO budget_reconciliations (
                    id, dashboard_spent_inr, ledger_spent_inr, delta_inr, notes, created_at
                ) VALUES (?, ?, ?, ?, ?, ?)
                """,
                (str(uuid.uuid4()), dashboard_spent_inr, ledger_spent, delta, notes, now),
            )
        return self.get_summary()

    def get_summary(self) -> dict[str, Any]:
        with self._connect() as conn:
            paused = self._is_paused(conn)
            rows = conn.execute(
                """
                SELECT product,
                       COUNT(*) AS request_count,
                       SUM(CASE WHEN status = 'settled' THEN 1 ELSE 0 END) AS settled_count,
                       SUM(CASE WHEN status = 'uncertain' THEN 1 ELSE 0 END) AS uncertain_count,
                       COALESCE(SUM(CASE WHEN status = 'reserved'
                           THEN reserved_inr ELSE effective_cost_inr END), 0.0) AS committed_inr,
                       COALESCE(SUM(base_cost_inr), 0.0) AS base_inr,
                       COALESCE(SUM(input_tokens), 0) AS input_tokens,
                       COALESCE(SUM(cached_input_tokens), 0) AS cached_input_tokens,
                       COALESCE(SUM(output_tokens), 0) AS output_tokens,
                       COALESCE(SUM(reasoning_tokens), 0) AS reasoning_tokens,
                       COALESCE(SUM(audio_seconds), 0.0) AS audio_seconds,
                       COALESCE(SUM(document_pages), 0) AS document_pages,
                       COALESCE(SUM(characters), 0) AS characters
                FROM api_usage_ledger
                WHERE status IN ('reserved', 'settled', 'uncertain')
                GROUP BY product
                """
            ).fetchall()

            recon = conn.execute(
                """
                SELECT dashboard_spent_inr, delta_inr, notes, created_at
                FROM budget_reconciliations
                ORDER BY created_at DESC LIMIT 1
                """
            ).fetchone()

        by_product: dict[str, dict[str, Any]] = {}
        total_committed = 0.0
        total_base = 0.0
        row_map = {row["product"]: row for row in rows}
        for product in SarvamProduct:
            row = row_map.get(product.value)
            cap = get_product_cap_inr(product, self._settings)
            committed = float(row["committed_inr"]) if row else 0.0
            total_committed += committed
            total_base += float(row["base_inr"]) if row else 0.0
            by_product[product.value] = {
                "cap_inr": cap,
                "committed_inr": round(committed, 6),
                "remaining_inr": round(max(cap - committed, 0.0), 6),
                "base_inr": round(float(row["base_inr"]) if row else 0.0, 6),
                "request_count": int(row["request_count"]) if row else 0,
                "settled_count": int(row["settled_count"]) if row else 0,
                "uncertain_count": int(row["uncertain_count"]) if row else 0,
                "input_tokens": int(row["input_tokens"]) if row else 0,
                "cached_input_tokens": int(row["cached_input_tokens"]) if row else 0,
                "output_tokens": int(row["output_tokens"]) if row else 0,
                "reasoning_tokens": int(row["reasoning_tokens"]) if row else 0,
                "audio_seconds": round(float(row["audio_seconds"]) if row else 0.0, 2),
                "document_pages": int(row["document_pages"]) if row else 0,
                "characters": int(row["characters"]) if row else 0,
            }

        dev_ceiling = self._settings.dev_budget_ceiling_inr
        dashboard_floor = float(recon["dashboard_spent_inr"]) if recon else 0.0
        effective_total = max(total_committed, dashboard_floor)
        return {
            "total_balance_inr": self._settings.total_balance_inr,
            "dev_ceiling_inr": dev_ceiling,
            "reserved_demo_inr": self._settings.reserved_demo_inr,
            "safety_margin_multiplier": self._settings.safety_margin_multiplier,
            "total_base_inr": round(total_base, 6),
            "total_effective_inr": round(effective_total, 6),
            "dev_remaining_inr": round(max(dev_ceiling - effective_total, 0.0), 6),
            "paid_calls_paused": paused or effective_total >= dev_ceiling,
            "products": by_product,
            "last_reconciliation": dict(recon) if recon else None,
        }

    def get_cached(self, cache_key: str) -> dict[str, Any] | None:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT response_json FROM response_cache WHERE cache_key = ?",
                (cache_key,),
            ).fetchone()
        if not row:
            return None
        return json.loads(row["response_json"])

    def put_cached(
        self,
        *,
        cache_key: str,
        product: SarvamProduct,
        model: str,
        response: dict[str, Any],
    ) -> None:
        with self._connect() as conn:
            conn.execute(
                """
                INSERT OR REPLACE INTO response_cache (
                    cache_key, product, model, response_json, created_at
                ) VALUES (?, ?, ?, ?, ?)
                """,
                (
                    cache_key,
                    product.value,
                    model,
                    json.dumps(response, ensure_ascii=False),
                    self._now(),
                ),
            )
