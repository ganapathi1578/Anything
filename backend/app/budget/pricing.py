"""Pricing definitions and cost estimators for Sarvam AI products (INR).

Official Pay-As-You-Go baseline rates verified December 2026 (pre-GST).
All rates are configurable via Settings so updates never require code changes.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from enum import StrEnum

from app.config import Settings


class SarvamProduct(StrEnum):
    SARVAM_105B = "sarvam_105b"
    SARVAM_PRISM = "sarvam_prism"
    EMBEDDING_GEMMA_2 = "embeddinggemma_2"
    DOC_AI = "doc_ai"
    SAARAS_V4 = "saaras_v4"
    BULBUL_V4_FLASH = "bulbul_v4_flash"
    TRANSLATION = "translation"


@dataclass(frozen=True)
class UsageMetrics:
    """Billable usage quantities captured per API call."""

    input_tokens: int = 0
    cached_input_tokens: int = 0
    output_tokens: int = 0
    reasoning_tokens: int = 0
    audio_seconds: float = 0.0
    document_pages: int = 0
    characters: int = 0
    doc_ai_mode: str = "parse"  # parse | extract_basic | extract_advanced
    diarization: bool = False


def get_product_cap_inr(product: SarvamProduct, settings: Settings) -> float:
    return {
        SarvamProduct.SARVAM_105B: settings.cap_sarvam_105b_inr,
        SarvamProduct.SARVAM_PRISM: settings.cap_prism_inr,
        SarvamProduct.EMBEDDING_GEMMA_2: settings.cap_embedding_inr,
        SarvamProduct.DOC_AI: settings.cap_doc_ai_inr,
        SarvamProduct.SAARAS_V4: settings.cap_saaras_inr,
        SarvamProduct.BULBUL_V4_FLASH: settings.cap_bulbul_inr,
        SarvamProduct.TRANSLATION: settings.cap_translation_inr,
    }[product]


def compute_base_cost_inr(
    product: SarvamProduct,
    metrics: UsageMetrics,
    settings: Settings,
) -> float:
    """Calculate pre-margin INR cost for a Sarvam product using verified units."""

    if product == SarvamProduct.SARVAM_105B:
        # Billed reasoning tokens share the output token billing rate.
        billable_input = max(metrics.input_tokens - metrics.cached_input_tokens, 0)
        total_output = metrics.output_tokens + metrics.reasoning_tokens
        return (
            (billable_input / 1_000_000.0) * settings.price_105b_input_per_1m
            + (metrics.cached_input_tokens / 1_000_000.0) * settings.price_105b_cached_input_per_1m
            + (total_output / 1_000_000.0) * settings.price_105b_output_per_1m
        )

    if product == SarvamProduct.SARVAM_PRISM:
        return (metrics.input_tokens / 1_000_000.0) * settings.price_prism_input_per_1m

    if product == SarvamProduct.EMBEDDING_GEMMA_2:
        return (metrics.input_tokens / 1_000_000.0) * settings.price_embedding_input_per_1m

    if product == SarvamProduct.DOC_AI:
        per_page = {
            "parse": settings.price_doc_ai_parse_per_page,
            "extract_basic": settings.price_doc_ai_extract_basic_per_page,
            "extract_advanced": settings.price_doc_ai_extract_advanced_per_page,
        }.get(metrics.doc_ai_mode, settings.price_doc_ai_parse_per_page)
        return max(metrics.document_pages, 0) * per_page

    if product == SarvamProduct.SAARAS_V4:
        # Billed per second, rounded up to the nearest second per request.
        billed_seconds = math.ceil(max(metrics.audio_seconds, 0.0))
        rate_per_min = (
            settings.price_saaras_diarization_per_min
            if metrics.diarization
            else settings.price_saaras_per_min
        )
        return (billed_seconds / 60.0) * rate_per_min

    if product == SarvamProduct.BULBUL_V4_FLASH:
        return (max(metrics.characters, 0) / 1_000.0) * settings.price_bulbul_v4_flash_per_1k_chars

    if product == SarvamProduct.TRANSLATION:
        return (max(metrics.characters, 0) / 1_000.0) * settings.price_translate_per_1k_chars

    raise ValueError(f"Unsupported Sarvam product: {product}")


def apply_safety_margin(base_cost_inr: float, settings: Settings) -> float:
    return round(max(base_cost_inr, 0.0) * settings.safety_margin_multiplier, 6)


def estimate_cost_inr(
    product: SarvamProduct,
    metrics: UsageMetrics,
    settings: Settings,
) -> float:
    return apply_safety_margin(compute_base_cost_inr(product, metrics, settings), settings)


def estimate_tokens(text: str) -> int:
    """Conservative token estimate (Indic scripts tokenize denser than ASCII)."""
    if not text:
        return 0
    ascii_chars = sum(1 for ch in text if ord(ch) < 128)
    non_ascii_chars = len(text) - ascii_chars
    return max(1, math.ceil(ascii_chars / 3.5 + non_ascii_chars * 1.1))
