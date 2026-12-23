# frozen_string_literal: true

module FriendlyPhotos
  module Proof
    # One person on a contact sheet: who they are, which photo the report
    # picked for them and where it came from. show_image is false for
    # booking photos and scene or camera stills, which are named but never
    # drawn.
    Entry = Struct.new(:person, :case_slug, :place, :image_url, :source, :reason, :show_image,
                       :note, keyword_init: true) do
      def show_image?
        show_image && !image_url.to_s.empty?
      end
    end
  end
end
