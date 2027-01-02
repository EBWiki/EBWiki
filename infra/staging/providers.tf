provider "railway" {
  # RAILWAY_TOKEN in the environment (Doppler ebwiki/infra only). Never in GitHub Actions.
}

provider "doppler" {
  # DOPPLER_TOKEN in the environment (Doppler ebwiki/infra for apply). Never commit token values.
}

provider "cloudflare" {
  alias     = "ebwiki"
  api_token = var.cloudflare_dns_api_token
}

# token_maker: CLOUDFLARE_TOKEN_MAKER (API Tokens Edit). Creates scoped R2 runtime tokens only.
provider "cloudflare" {
  alias     = "token_maker"
  api_token = var.cloudflare_token_maker
}

# r2_staging_admin: short-lived Workers R2 Storage Write token for bucket creation.
provider "cloudflare" {
  alias     = "r2_staging_admin"
  api_token = cloudflare_api_token.r2_staging_case_uploads_admin.value
}
