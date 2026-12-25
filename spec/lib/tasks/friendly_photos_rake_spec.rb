# frozen_string_literal: true

describe 'friendly_photos:review_list' do
  include_context 'rake'

  around do |example|
    previous = ENV.fetch('FORMAT', nil)
    ENV['FORMAT'] = nil
    example.run
  ensure
    ENV['FORMAT'] = previous
  end

  before { allow(FriendlyPhotoReviewList).to receive(:call).and_return("# list\n") }

  context 'when stdout is a terminal' do
    let(:tty_stdout) do
      StringIO.new.tap { |io| io.define_singleton_method(:tty?) { true } }
    end

    around do |example|
      previous_stdout = $stdout
      $stdout = tty_stdout
      example.run
    ensure
      $stdout = previous_stdout
    end

    it 'prints the terminal review list with the service default when no count is given' do
      subject.invoke
      expect(tty_stdout.string).to eq("# list\n")
      expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :terminal)
    end

    it 'passes a given limit' do
      subject.invoke('3')
      expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :terminal, limit: 3)
    end

    it 'parses a leading-zero count as decimal' do
      subject.invoke('010')
      expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :terminal, limit: 10)
    end

    it 'uses markdown format when requested via the task argument' do
      subject.invoke('3', 'markdown')
      expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :markdown, limit: 3)
    end

    it 'uses markdown format when requested via FORMAT=markdown' do
      ENV['FORMAT'] = 'markdown'
      subject.invoke
      expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :markdown)
    end
  end

  context 'when stdout is redirected to a file or pipe' do
    it 'defaults to markdown format so saved files preserve exact link destinations' do
      expect { subject.invoke }.to output("# list\n").to_stdout
      expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :markdown)
    end

    it 'allows overriding back to terminal format via FORMAT=terminal' do
      ENV['FORMAT'] = 'terminal'
      expect { subject.invoke }.to output.to_stdout
      expect(FriendlyPhotoReviewList).to have_received(:call).with(format: :terminal)
    end
  end

  context 'when an unsupported format is given' do
    it 'exits with an error naming the allowed formats' do
      ENV['FORMAT'] = 'html'
      expect { expect { subject.invoke }.to raise_error(SystemExit) }
        .to output(/format must be one of terminal, markdown/).to_stderr
    end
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
