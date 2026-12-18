# frozen_string_literal: true

module FriendlyPhotos
  # The words and address patterns NewsMatch uses to tell a photo of the
  # person from site artwork, story pictures and namesakes' pages.
  module NewsPatterns
    # Site artwork and stock pictures rather than a photo of anyone. Also a
    # news site's own artwork folder ("tncms/custom/image") and the share
    # cards memorial sites draw from a template ("meta_img").
    NOT_A_PHOTO = /logo|placeholder|default|favicon|icon|sprite|blank|spacer|fallback|
                   share[-_]?image|social[-_]?share|generic|avatar[-_]?missing|no[-_]?image|
                   no[-_]?photo|filler|stock|thinkstock|getty|file[-_]?photos?|nameplate|
                   tile|patch|facebook|fb[-_]share|twitter[-_]card|custom.image|meta[-_]?img/ix
    # Pictures of the incident rather than of the person. A street block in
    # the file name ("2400 block Elvans Rd") marks a picture of a place.
    STORY_PHOTO = /police|\bois\b|[-_]ois[-_.]|shooting|crash|scene|tape|cruiser|deputy|officer|
                   standoff|pursuit|sheriff|swat|squad|crime|lights|protest|rally|vigil|court|
                   gun|robbery|taser|\bchp\b|[-_]chp[-_.]|stabbing|freeway|highway|ambulance|
                   hospital|[-_]file[-_.]|bodycam|body[-_]cam|weapon|knife|
                   \d+(?:\+|%20|[-_\s])block\b/ix
    # Words that point to a crime scene or injury picture. Reviewers check
    # these by eye; EBWiki doesn't show such pictures of people.
    SCENE = /\b(autopsy|crime[\s_-]?scene|blood\w*|injur\w*|wound\w*|corpse|dead[\s_-]?body|
             body[\s_-]bag|morgue|coroner)\b/ix
    # Headlines about a protest, where a captioned photo is usually of the
    # crowd or a sign rather than of the person.
    CROWD_TITLE = /\b(protest\w*|rall(y|ies)|vigil|march(es)?)\b/i
    # Video stills from police cameras, which may show the death itself.
    CAMERA_STILL = /\b(body[\s-]?cam\w*|dash[\s-]?cam\w*|footage)\b|screen[-_\s]?shot/i
    # The years in a memorial title, "(1965-2006)" or "(1965 - 2006)".
    LIFE_YEARS = /\((\d{4})\s*[-\u2013]\s*(\d{4})\)/
    # Title openings and words that mark a memorial or obituary page.
    MEMORIAL_PREFIX = /\A(rip|r\.i\.p\.?|in memory of|remembering|obituary:?)\s+/i
    MEMORIAL_WORDS = /\b(obituary|obituaries|memorial|age\s+\d+|funeral|legacy|tribute|
                      remembered|find\s+a\s+grave)\b|\(\d{4}/ix
    # Most words a memorial page's title has after the name ("- Site Name").
    MEMORIAL_TAIL = 2
    # Words that make a short title a news headline ("Jane Doe shot").
    HEADLINE_WORDS = /\A(shot|killed|kills|dies|died|dead|slain|arrested|charged|shooting|
                       police|officers?|cops?|tased|death|beaten|sues|lawsuit|video|says|
                       family|case|trial|verdict|update|identified|named)\z/ix
  end
end
