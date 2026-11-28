from pydantic_settings import BaseSettings, SettingsConfigDict

class Settings(BaseSettings):
    app_name: str = "Family Finance 360"
    environment: str = "development"
    api_prefix: str = "/api/v1"
    database_url: str
    jwt_secret_key: str
    access_token_expire_minutes: int = 20
    cors_origins: str = "http://localhost:5173,http://127.0.0.1:5173,http://localhost:4173,http://127.0.0.1:4173,https://family-finance-360-frontend.onrender.com"

    # Email / OTP Settings (SMTP or Resend)
    smtp_host: str | None = None
    smtp_port: int = 587
    smtp_user: str | None = None
    smtp_password: str | None = None
    smtp_from: str | None = None
    smtp_use_tls: bool = True
    smtp_use_ssl: bool = False
    resend_api_key: str | None = None
    resend_from: str | None = None
    otp_expire_minutes: int = 10

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    @property
    def cors_origin_list(self) -> list[str]:
        return [origin.strip() for origin in self.cors_origins.split(",") if origin.strip()]

    @property
    def is_email_configured(self) -> bool:
        return bool(self.resend_api_key) or bool(self.smtp_host and self.smtp_user and self.smtp_password)

settings = Settings()
