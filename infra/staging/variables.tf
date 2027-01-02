variable "state_passphrase" {
  type        = string
  description = "State and plan encryption passphrase, at least 16 characters. Set TF_VAR_state_passphrase. Never commit it."
  sensitive   = true
}

variable "cloudflare_dns_api_token" {
  type        = string
  description = "Cloudflare API token for ebwiki.org staging DNS. Set TF_VAR_cloudflare_dns_api_token from Doppler ebwiki/infra."
  sensitive   = true
  default     = null
}

variable "cloudflare_token_maker" {
  type        = string
  description = "Cloudflare API token with permission to create other API tokens (from grandkru/prd). Set TF_VAR_cloudflare_token_maker in ebwiki/infra."
  sensitive   = true
}

variable "cloudflare_r2_account_id" {
  type        = string
  description = "Cloudflare account ID that owns staging case-upload R2 buckets. Set TF_VAR_cloudflare_r2_account_id from CLOUDFLARE_ACCOUNT_ID in ebwiki/infra."
}

variable "write_storage_doppler_secrets" {
  type        = bool
  description = "When true, write STORAGE_* secrets to Doppler stg. Leave false until portrait backfill completes so deploys keep the old bucket until objects exist."
  default     = false
}

variable "r2_staging_admin_token_nonce" {
  type        = string
  description = "Bump (TF_VAR_r2_staging_admin_token_nonce) when the short-lived R2 admin token expired so apply mints a fresh Workers R2 Storage Write token."
  default     = "v1"
}

variable "cloudflare_zone_id" {
  type        = string
  description = "Cloudflare zone ID for ebwiki.org (staging.ebwiki.org)."
}

variable "cloudflare_staging_dns_record_id" {
  type        = string
  description = "Cloudflare DNS record ID for the existing staging.ebwiki.org CNAME (adopt)."
}

variable "staging_hostname" {
  type        = string
  description = "Public staging hostname on Railway and in Doppler HOST."
  default     = "staging.ebwiki.org"
}

variable "doppler_project" {
  type        = string
  description = "Doppler project that holds staging secrets."
  default     = "ebwiki"
}

variable "doppler_config" {
  type        = string
  description = "Doppler config the Railway runtime loads via DOPPLER_TOKEN."
  default     = "stg"
}

variable "staging_runtime_doppler_token" {
  type        = string
  description = "Read-only Doppler service token for Railway (ebwiki/stg). Set TF_VAR_staging_runtime_doppler_token from ebwiki/infra after first-time setup."
  sensitive   = true
}

variable "staging_basic_auth_username" {
  type        = string
  description = "HTTP basic auth username for staging (STAGING_USERNAME). Set TF_VAR_staging_basic_auth_username in ebwiki/infra."
  sensitive   = true
}

variable "railway_project_id" {
  type        = string
  description = "Existing Railway project ID. Set TF_VAR_railway_project_id (GitHub variable or tfvars, not committed)."
}

variable "railway_service_id" {
  type        = string
  description = "Existing Railway service ID. Set TF_VAR_railway_service_id (GitHub variable or tfvars, not committed)."
}

variable "railway_environment_name" {
  type        = string
  description = "Railway environment name for the staging service."
  default     = "production"
}

variable "railway_service_domain_fqdn" {
  type        = string
  description = "Existing Railway public hostname for import. Set TF_VAR_railway_service_domain_fqdn (not committed)."
}
