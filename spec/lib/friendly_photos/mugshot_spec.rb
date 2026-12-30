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

    it 'flags a picture whose file name alone says it is a booking photo' do
      marked = hit(title: 'Jane Doe')
      marked.image_url = 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_mug%20shot.jpg?utm_source=x'

      expect(described_class.marked?(marked)).to be(true)
    end

    it 'flags booking photo wording' do
      expect(described_class.marked?(hit(description: 'County jail booking photo'))).to be(true)
    end

    [
      'Flynn Ashgrove inmate photo',
      'Cleo Marrowdale jail intake photo',
      'Prison ID photo, 1998',
      'File:Jane_Doe_custody_photo.jpg'
    ].each do |text|
      it "flags custody photo wording #{text.inspect}" do
        expect(described_class.marked?(hit(description: text))).to be(true)
      end
    end

    it 'does not flag custody words that do not name the photo' do
      expect(described_class.marked?(hit(description: 'Portrait taken after release from prison'))).to be(false)
      expect(described_class.marked?(hit(description: 'Jail reform rally, photo by a friend'))).to be(false)
      expect(described_class.marked?(hit(description: 'Family photo at the jailhouse museum'))).to be(false)
    end

    it 'does not flag ordinary arrest wording or words that contain "mug shot"' do
      expect(described_class.marked?(hit(description: 'Arrested at a protest in 2014'))).to be(false)
      expect(described_class.marked?(hit(description: 'A smug shot of the team'))).to be(false)
    end
  end
end
