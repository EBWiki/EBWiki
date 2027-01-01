# frozen_string_literal: true

class StagingUserScrub
  # Counts of personal data still stored. Clean means every count is zero.
  Report = Struct.new(:users, :real_emails, :usable_passwords, :open_tokens, :sign_in_ips,
                      :stored_times, :account_names, :profile_links, :filled_profiles,
                      :other_records, keyword_init: true) do
    def clean?
      [real_emails, usable_passwords, open_tokens, sign_in_ips, stored_times,
       account_names, profile_links, filled_profiles, *other_records.values].all?(&:zero?)
    end

    def summary
      ["users: #{users}, real emails: #{real_emails}",
       "usable password hashes: #{usable_passwords}",
       "open reset or confirmation tokens: #{open_tokens}",
       "stored sign-in IPs: #{sign_in_ips}",
       "remember-me or reset-request times: #{stored_times}",
       "account names not replaced: #{account_names}",
       "profile links not replaced: #{profile_links}",
       "users with profile fields: #{filled_profiles}",
       *other_records.map { |label, count| "#{label}: #{count}" }].join(', ')
    end
  end
end
