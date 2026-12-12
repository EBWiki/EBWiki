# frozen_string_literal: true

# Portrait search and rights-link checks with no web framework inside.
# Rails calls these objects from the photo finder. A Hanami action can call
# the same objects: pass an HTTP client and an error reporter, then save the
# chosen photo with that app's own case store.
require_relative 'friendly_photos/hit'
require_relative 'friendly_photos/plain_text'
require_relative 'friendly_photos/request_error'
require_relative 'friendly_photos/source_policy'
require_relative 'friendly_photos/rights_path'
require_relative 'friendly_photos/attribution'
require_relative 'friendly_photos/mugshot'
require_relative 'friendly_photos/error_reporter'
require_relative 'friendly_photos/http_client'
require_relative 'friendly_photos/commons_rights'
require_relative 'friendly_photos/wikipedia_source'
require_relative 'friendly_photos/commons_source'
require_relative 'friendly_photos/openverse_source'
require_relative 'friendly_photos/candidate_search'
require_relative 'friendly_photos/apply_candidate'
require_relative 'friendly_photos/submission'
require_relative 'friendly_photos/review_list'
require_relative 'friendly_photos/signed_candidate'
require_relative 'friendly_photos/case_record'
require_relative 'friendly_photos/case_export'
require_relative 'friendly_photos/person_name'
require_relative 'friendly_photos/person'
