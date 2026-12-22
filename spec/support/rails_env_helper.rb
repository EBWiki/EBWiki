# frozen_string_literal: true

# Stubs Rails.env for one example, as code that reads Rails.env at run time would see it.
module RailsEnvHelper
  def stub_rails_env(name)
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new(name))
  end
end
