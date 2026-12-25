# frozen_string_literal: true

module Ebwiki
  module PreCommit
    class Cli
      def self.run_static!(repo_root: Dir.pwd)
        Runner.new(repo_root: repo_root).call or abort
      end
    end
  end
end
