# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Version of your assets, change this if you want to expire all your assets.
Rails.application.config.assets.version = '1.0'

# Add additional assets to the asset load path.
# Rails.application.config.assets.paths << Emoji.images_path
# Leave node_modules off this path. Propshaft takes the first match, so the npm
# copy of ckeditor/config.js would replace the ckeditor gem's editor settings.

# Look in the app's own JavaScript folders before any gem's. Propshaft puts app
# paths ahead of gem paths, but gems installed inside the app folder (CI uses
# vendor/bundle) count as app paths. The momentjs-rails copy of moment.js then
# replaces vendor/javascript/moment.js, and all JavaScript on the page stops.
# This runs after initialize because gems add their own paths until then.
Rails.application.config.after_initialize do |app|
  app.config.assets.paths.unshift(
    Rails.root.join('app/javascript'),
    Rails.root.join('vendor/javascript')
  )
end

# Precompile additional assets.
# application.js, application.css, and all non-JS/CSS in the app/assets
# folder are already added.
# Rails.application.config.assets.precompile += %w( admin.js admin.css )
