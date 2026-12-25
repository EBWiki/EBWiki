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

variable "staging_expected_postgres_db" {
  type        = string
  description = "Exact PostgreSQL database name expected by StagingUserScrub on staging (synced to ebwiki/stg from ebwiki/infra, independent of DATABASE_URL)."
  default     = null
}

variable "staging_expected_postgres_host" {
  type        = string
  description = "PostgreSQL server host expected by StagingUserScrub on staging (synced to ebwiki/stg from ebwiki/infra, independent of DATABASE_URL)."
  default     = null
}

variable "staging_expected_postgres_port" {
  type        = string
  description = "Optional PostgreSQL server port expected by StagingUserScrub on staging (synced to ebwiki/stg from ebwiki/infra, independent of DATABASE_URL)."
  default     = null
}
