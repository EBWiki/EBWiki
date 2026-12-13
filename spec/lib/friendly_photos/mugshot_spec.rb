# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::Mugshot do
  def hit(title: 'File:Portrait.jpg', description: '', author: 'Editor')
    FriendlyPhotos::Hit.new(title: title, description: description, author: author)
  end

  describe '.marked?' do
    [
      'Mugshot of Al Capone',
      'Mug shot of Al Capone',
      'Mug-shot of Al Capone',
      'MUG  SHOT, 1929'
    ].each do |description|
      it "flags the description #{description.inspect}" do
        expect(described_class.marked?(hit(description: description))).to be(true)
      end
    end

    it 'flags a Commons file name that spells it with an underscore' do
      expect(described_class.marked?(hit(title: 'File:Al_Capone_mug_shot.jpg'))).to be(true)
    end

    it 'flags booking photo wording' do
      expect(described_class.marked?(hit(description: 'County jail booking photo'))).to be(true)
    end

    it 'does not flag ordinary arrest wording or words that contain "mug shot"' do
      expect(described_class.marked?(hit(description: 'Arrested at a protest in 2014'))).to be(false)
      expect(described_class.marked?(hit(description: 'A smug shot of the team'))).to be(false)
    end
  end
end
