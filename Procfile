release: bash release-tasks.sh
web: bundle exec puma -t 1:1 -b tcp://[::]:${PORT:-3000} -e ${RACK_ENV:-development}
