# Private R2 bucket for staging case portrait uploads (CarrierWave).
# Apply is operator-driven; this file only declares desired state.

data "cloudflare_api_token_permission_groups_list" "r2_storage_write" {
  provider = cloudflare.token_maker
  name     = "Workers%20R2%20Storage%20Write"
  scope    = "com.cloudflare.api.account"

  lifecycle {
    postcondition {
      condition     = length(self.result) == 1
      error_message = "Expected exactly one Cloudflare permission group named Workers R2 Storage Write for account scope."
    }
  }
}

data "cloudflare_api_token_permission_groups_list" "r2_bucket_item_write" {
  provider = cloudflare.token_maker
  name     = "Workers%20R2%20Storage%20Bucket%20Item%20Write"
  scope    = "com.cloudflare.edge.r2.bucket"

  lifecycle {
    postcondition {
      condition     = length(self.result) == 1
      error_message = "Expected exactly one Cloudflare permission group named Workers R2 Storage Bucket Item Write for bucket scope."
    }
  }
}

# Short-lived admin token for bucket creation (24h from apply). ignore_changes
# on expires_on avoids plan churn; when the token expires, the provider drops it
# from state on read and the next apply plans a replacement.
resource "cloudflare_api_token" "r2_staging_case_uploads_admin" {
  provider   = cloudflare.token_maker
  name       = "ebwiki-staging-r2-case-uploads-admin"
  expires_on = timeadd(timestamp(), "24h")

  policies = [{
    effect = "allow"
    permission_groups = [{
      id = data.cloudflare_api_token_permission_groups_list.r2_storage_write.result[0].id
    }]
    resources = jsonencode({
      "com.cloudflare.api.account.${var.cloudflare_r2_account_id}" = "*"
    })
  }]

  lifecycle {
    ignore_changes = [expires_on]
  }
}

resource "cloudflare_r2_bucket" "staging_case_uploads" {
  provider   = cloudflare.r2_staging_admin
  account_id = var.cloudflare_r2_account_id
  name       = local.staging_case_uploads_bucket_name
  location   = "enam"

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [cloudflare_api_token.r2_staging_case_uploads_admin]
}

locals {
  staging_case_uploads_bucket_name         = "ebwiki-staging-case-uploads"
  staging_case_uploads_bucket_resource_key = "com.cloudflare.edge.r2.bucket.${var.cloudflare_r2_account_id}_default_${local.staging_case_uploads_bucket_name}"
  staging_case_uploads_s3_endpoint         = "https://${var.cloudflare_r2_account_id}.r2.cloudflarestorage.com"
}

resource "cloudflare_api_token" "staging_case_uploads_runtime" {
  provider = cloudflare.token_maker
  name     = "ebwiki-staging-case-uploads-runtime"

  policies = [{
    effect = "allow"
    permission_groups = [{
      id = data.cloudflare_api_token_permission_groups_list.r2_bucket_item_write.result[0].id
    }]
    resources = jsonencode({
      (local.staging_case_uploads_bucket_resource_key) = "*"
    })
  }]

  depends_on = [cloudflare_r2_bucket.staging_case_uploads]
}

resource "doppler_secret" "staging_storage_bucket" {
  count   = var.write_storage_doppler_secrets ? 1 : 0
  project = var.doppler_project
  config  = var.doppler_config
  name    = "STORAGE_BUCKET"
  value   = local.staging_case_uploads_bucket_name
}

resource "doppler_secret" "staging_storage_endpoint" {
  count   = var.write_storage_doppler_secrets ? 1 : 0
  project = var.doppler_project
  config  = var.doppler_config
  name    = "STORAGE_ENDPOINT"
  value   = local.staging_case_uploads_s3_endpoint
}

resource "doppler_secret" "staging_storage_access_key_id" {
  count   = var.write_storage_doppler_secrets ? 1 : 0
  project = var.doppler_project
  config  = var.doppler_config
  name    = "STORAGE_ACCESS_KEY_ID"
  value   = cloudflare_api_token.staging_case_uploads_runtime.id
}

resource "doppler_secret" "staging_storage_secret_access_key" {
  count   = var.write_storage_doppler_secrets ? 1 : 0
  project = var.doppler_project
  config  = var.doppler_config
  name    = "STORAGE_SECRET_ACCESS_KEY"
  value   = sha256(cloudflare_api_token.staging_case_uploads_runtime.value)
}