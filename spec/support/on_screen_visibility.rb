# frozen_string_literal: true

# Asks the browser whether an element is really painted where a reader can see it.
#
# Capybara's own visibility check only looks at display and visibility. A credit can
# still be unreadable when CSS sets opacity to 0, shrinks it to nothing, moves it off
# the page, clips part of it, or when another element is drawn on top of it. The
# check itself is in on_screen_visibility.js, next to this file: every text node and
# image inside the element must be on screen, unclipped and on top, line box by line
# box. Its header comment lists the rules.
module OnScreenVisibility
  Report = Struct.new(:found, :visible, :reason, keyword_init: true) do
    def to_s
      visible ? 'painted on screen' : "not painted on screen (#{reason})"
    end
  end

  # Capybara's evaluate_script sends "return " + script, so the script must start
  # with the expression: the file's leading comment lines are dropped here.
  SCRIPT = File.read(File.expand_path('on_screen_visibility.js', __dir__))
               .sub(%r{\A(?:[ \t]*//[^\n]*\n|[ \t]*\n)+}, '')
               .freeze

  module_function

  def report(page, selector)
    result = page.evaluate_script(SCRIPT, selector)
    Report.new(found: result['found'], visible: result['visible'], reason: result['reason'])
  end
end

RSpec::Matchers.define :be_painted_on_screen do
  match do |selector|
    @report = OnScreenVisibility.report(page, selector)
    @report.visible
  end

  failure_message do |selector|
    "expected #{selector} to be painted on screen, but it was #{@report}"
  end

  failure_message_when_negated do |selector|
    "expected #{selector} not to be painted on screen, but it was"
  end
end
