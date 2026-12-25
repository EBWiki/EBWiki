resource "random_password" "staging_password" {
  length  = 32
  special = false
}

resource "doppler_secret" "staging_username" {
  project = var.doppler_project
  config  = var.doppler_config
  name    = "STAGING_USERNAME"
  value   = var.staging_basic_auth_username
}

resource "doppler_secret" "staging_password" {
  project = var.doppler_project
  config  = var.doppler_config
  name    = "STAGING_PASSWORD"
  value   = random_password.staging_password.result
}

resource "doppler_secret" "staging_host" {
  project = var.doppler_project
  config  = var.doppler_config
  name    = "HOST"
  value   = var.staging_hostname
}

resource "doppler_secret" "staging_expected_postgres_db" {
  count   = trimspace(coalesce(var.staging_expected_postgres_db, " ")) != "" ? 1 : 0
  project = var.doppler_project
  config  = var.doppler_config
  name    = "STAGING_EXPECTED_POSTGRES_DB"
  value   = var.staging_expected_postgres_db
}

resource "doppler_secret" "staging_expected_postgres_host" {
  count   = trimspace(coalesce(var.staging_expected_postgres_host, " ")) != "" ? 1 : 0
  project = var.doppler_project
  config  = var.doppler_config
  name    = "STAGING_EXPECTED_POSTGRES_HOST"
  value   = var.staging_expected_postgres_host
}

resource "doppler_secret" "staging_expected_postgres_port" {
  count   = trimspace(coalesce(var.staging_expected_postgres_port, " ")) != "" ? 1 : 0
  project = var.doppler_project
  config  = var.doppler_config
  name    = "STAGING_EXPECTED_POSTGRES_PORT"
  value   = var.staging_expected_postgres_port
}
