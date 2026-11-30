# frozen_string_literal: true

require_relative 'pre_commit'

module Ebwiki
  module BrakemanGate
    module_function

    def verify_repo!(repo_root: Dir.pwd)
      logger = ->(_level, message) { warn("[brakeman-gate] #{message}") }
      PreCommit::BrakemanRunner.new(repo_root: repo_root).run_full_repo!(logger: logger)
    end
  end
end
