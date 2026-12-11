# frozen_string_literal: true

describe 'friendly_photos:review_list' do
  include_context 'rake'

  before { allow(FriendlyPhotoReviewList).to receive(:call).and_return("# list\n") }

  it 'prints the review list for 10 cases by default' do
    expect { subject.invoke }.to output("# list\n").to_stdout
    expect(FriendlyPhotoReviewList).to have_received(:call).with(limit: 10)
  end

  it 'passes a given limit' do
    expect { subject.invoke('3') }.to output.to_stdout
    expect(FriendlyPhotoReviewList).to have_received(:call).with(limit: 3)
  end

  it 'parses a leading-zero count as decimal' do
    expect { subject.invoke('010') }.to output.to_stdout
    expect(FriendlyPhotoReviewList).to have_received(:call).with(limit: 10)
  end

  it 'rejects a hexadecimal count' do
    expect { subject.invoke('0x10') }.to raise_error(SystemExit, /1 to 50/)
    expect(FriendlyPhotoReviewList).not_to have_received(:call)
  end

  it 'exits with an error for a limit that is not a number from 1 to 50' do
    expect { subject.invoke('ten') }.to raise_error(SystemExit, /1 to 50/)
    expect(FriendlyPhotoReviewList).not_to have_received(:call)
  end

  it 'exits with an error for a limit over 50' do
    expect { subject.invoke('51') }.to raise_error(SystemExit, /1 to 50/)
  end
end
