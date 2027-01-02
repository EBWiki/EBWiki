output "staging_hostname" {
  description = "Public staging hostname."
  value       = var.staging_hostname
}

output "railway_custom_domain_dns_target" {
  description = "CNAME target Railway assigns for the staging custom domain."
  value       = railway_custom_domain.staging.dns_record_value
}

output "cloudflare_staging_ebwiki_record_id" {
  description = "Cloudflare DNS record ID for staging.ebwiki.org."
  value       = cloudflare_dns_record.legacy_staging_ebwiki.id
}

output "staging_case_uploads_bucket_name" {
  description = "R2 bucket name for staging case portrait uploads."
  value       = local.staging_case_uploads_bucket_name
}

output "staging_case_uploads_s3_endpoint" {
  description = "S3-compatible endpoint for the staging case uploads bucket."
  value       = local.staging_case_uploads_s3_endpoint
}
