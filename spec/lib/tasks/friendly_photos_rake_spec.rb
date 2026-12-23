# frozen_string_literal: true

describe 'friendly_photos:review_list' do
  include_context 'rake'

  before { allow(FriendlyPhotoReviewList).to receive(:call).and_return("# list\n") }

  it 'prints the terminal review list with the service default when no count is given' do
    expect { subject.invoke }.to output("# list\n").to_stdout
    expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :terminal)
  end

  it 'passes a given limit' do
    expect { subject.invoke('3') }.to output.to_stdout
    expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :terminal, limit: 3)
  end

  it 'parses a leading-zero count as decimal' do
    expect { subject.invoke('010') }.to output.to_stdout
    expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :terminal, limit: 10)
  end

  context 'when the service refuses the count' do
    before { allow(FriendlyPhotoReviewList).to receive(:call).and_call_original }

    ['0x10', 'ten', '0', '51'].each do |given|
      it "exits with the service's message for #{given.inspect}" do
        expect { expect { subject.invoke(given) }.to raise_error(SystemExit) }
          .to output(/limit must be a whole number from 1 to 50/).to_stderr
      end
    end
  end
end
