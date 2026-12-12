# frozen_string_literal: true

require 'digest/md5'

RSpec.describe ActiveStorageBackfill::CasePhotos do
  let(:image_path) { Rails.root.join('app/assets/images/favicon.jpg') }
  let(:uploaded_file) { Rack::Test::UploadedFile.new(image_path, 'image/jpeg') }

  def attach_carrierwave_avatar(case_record)
    case_record.avatar = uploaded_file
    case_record.save!
    case_record.reload
  end

  describe 'copy verification' do
    let(:case_record) { create(:case) }

    it 'reads both copies and confirms matching bytes' do
      attach_carrierwave_avatar(case_record)
      described_class.call

      counts = described_class.call(verify_copies: true)

      expect(counts).to include(verified: 1, unverified: 0, errors: 0)
    end

    it 'flags a missing copy without creating one' do
      attach_carrierwave_avatar(case_record)

      counts = described_class.call(verify_copies: true)

      expect(counts).to include(verified: 0, unverified: 1)
      expect(case_record.reload.photo).not_to be_attached
    end

    it 'flags an existing attachment with different bytes' do
      attach_carrierwave_avatar(case_record)
      case_record.photo.attach(io: StringIO.new('different'), filename: 'different.jpg')

      counts = described_class.call(verify_copies: true)

      expect(counts).to include(verified: 0, unverified: 1)
    end

    it 'flags legacy URL-only cases for manual review' do
      case_record.update_columns(avatar: nil, default_avatar_url: 'https://example.com/photo.jpg')

      counts = described_class.call(verify_copies: true)

      expect(counts).to include(verified: 0, unverified: 1)
    end
  end

  describe '#call' do
    it 'attaches photo with the same byte checksum as the CarrierWave avatar' do
      case_record = create(:case)
      attach_carrierwave_avatar(case_record)
      source_bytes = File.binread(case_record.avatar.path)
      expected_checksum = Digest::MD5.base64digest(source_bytes)

      counts = described_class.call

      case_record.reload
      expect(case_record.photo).to be_attached
      expect(case_record.photo.blob.checksum).to eq(expected_checksum)
      expect(counts[:attached]).to eq(1)
      expect(counts[:scanned]).to eq(1)
    end

    it 'is idempotent on a second run' do
      case_record = create(:case)
      attach_carrierwave_avatar(case_record)

      described_class.call
      case_record.reload
      first_blob_id = case_record.photo.blob.id

      counts = described_class.call

      case_record.reload
      expect(case_record.photo.blob.id).to eq(first_blob_id)
      expect(counts[:attached]).to eq(0)
      expect(counts[:skipped_already_attached]).to eq(1)
    end

    it 'skips cases with a blank avatar column' do
      case_record = create(:case)
      case_record.update_column(:avatar, nil)

      counts = described_class.call

      case_record.reload
      expect(case_record.photo).not_to be_attached
      expect(counts[:skipped_blank]).to eq(1)
    end

    it 'counts missing source files without raising' do
      case_record = create(:case)
      case_record.update_columns(avatar: 'no-such-avatar.jpg', default_avatar_url: nil)

      counts = nil
      expect { counts = described_class.call }.not_to raise_error

      expect(counts[:missing_file]).to eq(1)
      expect(case_record.reload.photo).not_to be_attached
    end

    it 'does not attach when dry_run is true' do
      case_record = create(:case)
      attach_carrierwave_avatar(case_record)

      counts = described_class.call(dry_run: true)

      case_record.reload
      expect(case_record.photo).not_to be_attached
      expect(counts[:attached]).to eq(0)
      expect(counts[:scanned]).to eq(1)
      expect(described_class.summary_line(counts)).to include('scanned=1', 'attached=0')
    end

    it 'attaches photo when avatar bytes are read from fog storage (no local path)' do
      case_record = create(:case)
      case_record.update_columns(avatar: 'remote-avatar.jpg', default_avatar_url: nil)
      fog_bytes = File.binread(image_path)
      fog_file = instance_double(
        CarrierWave::Storage::Fog::File,
        exists?: true,
        read: fog_bytes,
        filename: 'remote-avatar.jpg',
        content_type: 'image/jpeg'
      )
      allow(case_record.avatar).to receive(:file).and_return(fog_file)

      relation = Case.where(id: case_record.id)
      allow(Case).to receive(:order).with(:id).and_return(relation)
      allow(relation).to receive(:find_each).and_yield(case_record)

      counts = described_class.call

      case_record.reload
      expect(counts[:missing_file]).to eq(0)
      expect(counts[:attached]).to eq(1)
      expect(case_record.photo).to be_attached
      expect(case_record.photo.blob.checksum).to eq(Digest::MD5.base64digest(fog_bytes))
    end

    context 'when reading from fog storage fails' do
      let(:case_record) do
        create(:case).tap do |record|
          record.update_columns(avatar: 'remote-avatar.jpg', default_avatar_url: nil)
        end
      end
      let(:fog_file) do
        instance_double(
          CarrierWave::Storage::Fog::File,
          exists?: true, filename: 'remote-avatar.jpg', content_type: 'image/jpeg'
        )
      end

      before do
        allow(case_record.avatar).to receive(:file).and_return(fog_file)
        relation = Case.where(id: case_record.id)
        allow(Case).to receive(:order).with(:id).and_return(relation)
        allow(relation).to receive(:find_each).and_yield(case_record)
      end

      it 'counts a missing S3 object as missing_file' do
        allow(fog_file).to receive(:read).and_raise(Excon::Error::NotFound.new('404'))

        counts = described_class.call

        expect(counts[:missing_file]).to eq(1)
        expect(counts[:errors]).to eq(0)
        expect(case_record.reload.photo).not_to be_attached
      end

      it 'counts an S3 object that disappears after the existence check as missing_file' do
        # fog-aws returns an empty body when the GET finds no object (NoSuchKey)
        allow(fog_file).to receive(:read).and_return('')

        counts = described_class.call

        expect(counts[:missing_file]).to eq(1)
        expect(counts[:attached]).to eq(0)
        expect(counts[:errors]).to eq(0)
        expect(case_record.reload.photo).not_to be_attached
      end

      it 'counts an S3 permission error as an error, not a missing file' do
        allow(fog_file).to receive(:read).and_raise(Excon::Error::Forbidden.new('403'))

        counts = described_class.call

        expect(counts[:errors]).to eq(1)
        expect(counts[:missing_file]).to eq(0)
      end

      it 'counts a timeout as an error, not a missing file' do
        allow(fog_file).to receive(:read).and_raise(Excon::Error::Timeout.new('timeout'))

        counts = described_class.call

        expect(counts[:errors]).to eq(1)
        expect(counts[:missing_file]).to eq(0)
      end
    end

    context 'when CarrierWave stores avatars with fog' do
      let(:credentials) do
        { provider: 'AWS', aws_access_key_id: 'id', aws_secret_access_key: 'secret' }
      end
      let(:directories) { double('Fog directories', get: nil) }
      let(:fog_storage) { double('Fog storage', directories: directories) }

      before do
        allow(Case.uploaders[:avatar]).to receive_messages(
          storage: CarrierWave::Storage::Fog,
          fog_credentials: credentials,
          fog_directory: 'ebwiki-avatars'
        )
        allow(CarrierWave::Storage::Fog).to receive(:connection_cache).and_return({})
        allow(Fog::Storage).to receive(:new).with(credentials).and_return(fog_storage)
      end

      it 'fails before scanning when the S3 bucket does not exist' do
        allow(Case).to receive(:order)

        expect { described_class.call }
          .to raise_error(described_class::SourceBucket::Missing, /"ebwiki-avatars" does not exist/)
        expect(directories).to have_received(:get).with('ebwiki-avatars', max_keys: 1)
        expect(Case).not_to have_received(:order)
      end

      it 'scans the cases when the S3 bucket exists' do
        allow(directories).to receive(:get).and_return(double('Fog directory'))

        counts = described_class.call

        expect(directories).to have_received(:get).once
        expect(counts[:errors]).to eq(0)
      end
    end

    it 'leaves no attached photo when the upload fails, so a rerun copies it' do
      case_record = create(:case)
      attach_carrierwave_avatar(case_record)
      allow(ActiveStorage::Blob.service).to receive(:upload).and_raise(Errno::ENOSPC)

      counts = described_class.call

      expect(counts[:errors]).to eq(1)
      expect(counts[:attached]).to eq(0)
      expect(case_record.reload.photo).not_to be_attached

      allow(ActiveStorage::Blob.service).to receive(:upload).and_call_original
      rerun = described_class.call

      expect(rerun[:attached]).to eq(1)
      expect(case_record.reload.photo).to be_attached
      expect(case_record.photo.download).to eq(File.binread(case_record.avatar.path))
    end

    it 'skips an already attached case without reading the source again' do
      case_record = create(:case)
      attach_carrierwave_avatar(case_record)
      described_class.call
      case_record.reload

      relation = Case.where(id: case_record.id)
      allow(Case).to receive(:order).with(:id).and_return(relation)
      allow(relation).to receive(:find_each).and_yield(case_record)
      allow(case_record.avatar).to receive(:file).and_raise('source should not be read')

      counts = described_class.call

      expect(counts[:skipped_already_attached]).to eq(1)
      expect(counts[:errors]).to eq(0)
    end
  end
end
