"""Backend configuration loaded from environment variables."""

from __future__ import annotations

from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Runtime settings for the ANYTHING FastAPI gateway.

    API keys live exclusively in backend/.env and are never returned by any
    endpoint or written to logs.
    """

    model_config = SettingsConfigDict(
        env_prefix="ANYTHING_",
        env_file=str(Path(__file__).resolve().parent.parent / ".env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )

    mode: Literal["local", "freellmapi", "sarvam"] = "local"

    # FreeLLMAPI (OpenAI-compatible local gateway)
    freellmapi_base_url: str = Field(
        default="http://127.0.0.1:31415/v1",
        validation_alias="FREELLMAPI_BASE_URL",
    )
    freellmapi_api_key: str = Field(default="", validation_alias="FREELLMAPI_API_KEY")
    freellmapi_model: str = Field(
        default="nemotron-3-ultra-550b",
        validation_alias="FREELLMAPI_MODEL",
    )
    freellmapi_fallback_model: str = Field(
        default="auto",
        validation_alias="FREELLMAPI_FALLBACK_MODEL",
    )
    freellmapi_live_enabled: bool = Field(
        default=False,
        validation_alias="FREELLMAPI_LIVE_ENABLED",
    )
    freellmapi_timeout_seconds: float = Field(
        default=60.0,
        validation_alias="FREELLMAPI_TIMEOUT_SECONDS",
    )
    freellmapi_max_repair_attempts: int = Field(
        default=2,
        validation_alias="FREELLMAPI_MAX_REPAIR_ATTEMPTS",
    )
    freellmapi_context_token_budget: int = Field(
        default=4000,
        validation_alias="FREELLMAPI_CONTEXT_TOKEN_BUDGET",
    )

    # Sarvam AI (preserved for future use — never spent during FreeLLMAPI phase)
    sarvam_api_key: str = Field(default="", validation_alias="SARVAM_API_KEY")
    allow_live_sarvam: bool = False

    # Budget caps (INR)
    total_balance_inr: float = 100.0
    dev_budget_ceiling_inr: float = 60.0
    reserved_demo_inr: float = 40.0
    safety_margin_multiplier: float = 1.20

    cap_sarvam_105b_inr: float = 25.0
    cap_prism_inr: float = 2.0
    cap_embedding_inr: float = 2.0
    cap_doc_ai_inr: float = 20.0
    cap_saaras_inr: float = 6.0
    cap_bulbul_inr: float = 3.0
    cap_translation_inr: float = 2.0

    # Configurable official pricing (INR, pre-GST Pay-As-You-Go defaults, Dec 2026)
    price_105b_input_per_1m: float = 10.0
    price_105b_cached_input_per_1m: float = 0.25
    price_105b_output_per_1m: float = 25.0
    price_prism_input_per_1m: float = 4.0
    price_embedding_input_per_1m: float = 2.0
    price_doc_ai_parse_per_page: float = 0.50
    price_doc_ai_extract_basic_per_page: float = 1.00
    price_doc_ai_extract_advanced_per_page: float = 2.50
    price_saaras_per_min: float = 0.49
    price_saaras_diarization_per_min: float = 0.59
    price_bulbul_v4_flash_per_1k_chars: float = 2.00
    price_translate_per_1k_chars: float = 2.00

    # Limits & storage
    max_pdf_pages_without_confirm: int = 5
    max_audio_seconds: int = 120
    request_timeout_seconds: float = 30.0
    backend_db_path: str = "data/anything_backend.db"
    allowed_origins: str = "http://localhost:*,http://127.0.0.1:*,*"
    log_level: str = "INFO"

    def resolved_db_path(self) -> Path:
        path = Path(self.backend_db_path)
        if not path.is_absolute():
            path = Path(__file__).resolve().parent.parent / path
        path.parent.mkdir(parents=True, exist_ok=True)
        return path

    @property
    def freellmapi_configured(self) -> bool:
        return bool(self.freellmapi_base_url.strip() and self.freellmapi_api_key.strip())

    @property
    def live_freellmapi_enabled(self) -> bool:
        return self.freellmapi_live_enabled and self.freellmapi_configured

    @property
    def sarvam_configured(self) -> bool:
        return bool(self.sarvam_api_key.strip())

    @property
    def live_sarvam_enabled(self) -> bool:
        return self.mode == "sarvam" and self.allow_live_sarvam and self.sarvam_configured


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()
