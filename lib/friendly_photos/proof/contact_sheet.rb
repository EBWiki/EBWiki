# frozen_string_literal: true

require 'cgi'
require_relative '../site_avatar'

module FriendlyPhotos
  module Proof
    # Lays out one section as an HTML page: a grid of cards, each with the
    # photo (or why it isn't shown) beside the person's name, case, place,
    # source and how sure the match is. Every photo is drawn as the same
    # 250x250 square cut from its middle, the way the case page will show
    # it, with its original size underneath and a warning when it is too
    # small to fill the square. The page has a fixed width and a
    # height worked out from the number of cards, so a headless browser can
    # take one screenshot of all of it.
    class ContactSheet
      COLUMNS = 4
      CARD_WIDTH = 280
      CARD_HEIGHT = 430
      GAP = 16
      HEADER_HEIGHT = 90
      PHOTO_SIZE = SiteAvatar::SIDE

      # images: one ImageStore::Result per entry, in the same order.
      def initialize(section, images)
        @section = section
        @images = images
      end

      def width
        (COLUMNS * CARD_WIDTH) + ((COLUMNS + 1) * GAP)
      end

      def height
        rows = [(@section.people.size + COLUMNS - 1) / COLUMNS, 1].max
        HEADER_HEIGHT + (rows * (CARD_HEIGHT + GAP)) + GAP
      end

      def to_html
        <<~HTML
          <!DOCTYPE html>
          <html><head><meta charset="utf-8"><title>#{h(@section.title)}</title>
          <style>#{styles}</style></head>
          <body><h1>#{h(@section.title)} (#{@section.people.size})</h1>
          <div class="grid">#{cards}</div></body></html>
        HTML
      end

      private

      def cards
        return '<p class="empty">No one in this group.</p>' if @section.people.empty?

        @section.people.zip(@images).map { |entry, image| card(entry, image) }.join("\n")
      end

      def card(entry, image)
        <<~HTML
          <div class="card">
            <div class="photo">#{photo(entry, image)}</div>
            #{size_line(image)}
            <div class="name">#{h(entry.person)}</div>
            <div class="line">#{h(entry.case_slug)}</div>
            <div class="line">#{h(entry.place)}</div>
            <div class="line">#{h(entry.source)}</div>
            <div class="reason">#{h(entry.reason)}</div>
          </div>
        HTML
      end

      def photo(entry, image)
        return %(<img src="#{h(image.file)}" alt="">) if image&.file

        %(<span class="missing">#{h(entry.note || missing_message(image))}</span>)
      end

      def missing_message(image)
        if image&.error == 'too_large'
          return "photo too big to preview here (#{image.image_size || 'size unknown'})"
        end

        "photo didn't load (#{image&.error || 'no image'})"
      end

      def size_line(image)
        return '' unless image&.file

        css = image.image_size && SiteAvatar.fits?(image.image_size) ? 'size' : 'size small'
        %(<div class="#{css}">#{h(SiteAvatar.note(image.image_size))}</div>)
      end

      def styles
        <<~CSS
          body { margin: 0; padding: #{GAP}px; width: #{width - (2 * GAP)}px;
                 font: 13px/1.35 -apple-system, "DejaVu Sans", Arial, sans-serif;
                 background: #fff; color: #222; }
          h1 { font-size: 22px; margin: 8px 0 #{GAP}px; height: #{HEADER_HEIGHT - 40}px; }
          .grid { display: grid; grid-template-columns: repeat(#{COLUMNS}, #{CARD_WIDTH}px);
                  gap: #{GAP}px; }
          .card { height: #{CARD_HEIGHT - 18}px; border: 1px solid #ccc; border-radius: 6px;
                  padding: 8px; overflow: hidden; }
          .photo { width: #{PHOTO_SIZE}px; height: #{PHOTO_SIZE}px; margin: 0 auto 4px;
                   display: flex; align-items: center; justify-content: center;
                   background: #f2f2f2; overflow: hidden; }
          .photo img { width: #{PHOTO_SIZE}px; height: #{PHOTO_SIZE}px; object-fit: cover;
                       object-position: center; }
          .size { color: #555; font-size: 12px; text-align: center; }
          .size.small { color: #a33; font-weight: bold; }
          .missing { color: #a33; padding: 8px; text-align: center; }
          .name { font-weight: bold; font-size: 14px; }
          .line { color: #444; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
          .reason { color: #06c; }
        CSS
      end

      def h(text)
        CGI.escapeHTML(text.to_s)
      end
    end
  end
end
