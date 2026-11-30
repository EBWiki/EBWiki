# frozen_string_literal: true

require 'tmpdir'

describe 'cases:strip_blurb_html' do
  include_context 'rake'

  let(:task_path) { 'lib/tasks/blurbs' }
  let(:log_dir) { Dir.mktmpdir('blurb_html_strip') }
  let(:log_path) { File.join(log_dir, 'changes.jsonl') }

  let!(:plain_case) do
    create(:case, blurb: 'Plain text blurb with no tags.')
  end

  let!(:html_case) do
    record = create(:case, blurb: 'Placeholder')
    record.update_columns(blurb: '<p>Hello <b>world</b></p>')
    record
  end

  let!(:second_html_case) do
    record = create(:case, blurb: 'Placeholder')
    record.update_columns(blurb: '<script>x</script>Summary')
    record
  end

  after { FileUtils.remove_entry(log_dir) }

  def invoke_task(name = task_name)
    task = rake[name]
    task.reenable
    capture_stdout { task.invoke }
  end

  def capture_stdout
    previous_stdout = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = previous_stdout
  end

  def with_env(values)
    previous = values.keys.index_with { |key| ENV.fetch(key, nil) }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def blurbs
    [plain_case, html_case, second_html_case].map { |record| record.reload.blurb }
  end

  context 'when APPLY is not set' do
    it 'does not change blurbs and reports affected case ids' do
      output = with_env('LOG' => log_path) { invoke_task }

      expect(blurbs).to eq(
        ['Plain text blurb with no tags.', '<p>Hello <b>world</b></p>', '<script>x</script>Summary']
      )
      expect(output).to include('Cases with HTML in blurb: 2')
      expect(output).to include(html_case.id.to_s, html_case.slug)
      expect(output).to include(second_html_case.id.to_s, second_html_case.slug)
      expect(output).to include('Dry run only')
      expect(File.exist?(log_path)).to be(false)
    end
  end

  context 'when APPLY=1' do
    around do |example|
      with_env('APPLY' => '1', 'LOG' => log_path) { example.run }
    end

    it 'strips HTML from affected blurbs and leaves plain blurbs unchanged' do
      output = invoke_task

      expect(blurbs).to eq(['Plain text blurb with no tags.', 'Hello world', 'xSummary'])
      expect(output).to include('Updated 2 cases. Skipped 0 cases')
    end

    it 'writes the id, old blurb and new blurb of every affected case to the change log' do
      invoke_task

      rows = File.readlines(log_path).map { |line| JSON.parse(line) }
      expect(rows).to contain_exactly(
        { 'id' => html_case.id, 'old_blurb' => '<p>Hello <b>world</b></p>',
          'new_blurb' => 'Hello world' },
        { 'id' => second_html_case.id, 'old_blurb' => '<script>x</script>Summary',
          'new_blurb' => 'xSummary' }
      )
    end

    it 'does nothing on a second run' do
      invoke_task
      expect(blurbs).to eq(['Plain text blurb with no tags.', 'Hello world', 'xSummary'])

      output = nil
      expect { output = invoke_task }.not_to(change { blurbs })
      expect(output).to include('Cases with HTML in blurb: 0', 'Updated 0 cases')
    end
  end

  describe 'BlurbHtmlStripper.apply!' do
    it 'leaves a blurb an editor changed after the scan' do
      affected = BlurbHtmlStripper.affected_cases
      html_case.update_columns(blurb: 'Edited by an editor')

      summary = BlurbHtmlStripper.apply!(affected, log_path: log_path)

      expect(html_case.reload.blurb).to eq('Edited by an editor')
      expect(second_html_case.reload.blurb).to eq('xSummary')
      expect(summary).to include('Updated 1 case. Skipped 1 case changed since the scan.')
    end
  end

  describe 'cases:restore_blurb_html' do
    before do
      with_env('APPLY' => '1', 'LOG' => log_path) { invoke_task }
    end

    it 'reports without writing when APPLY is not set' do
      output = with_env('LOG' => log_path) { invoke_task('cases:restore_blurb_html') }

      expect(blurbs).to eq(['Plain text blurb with no tags.', 'Hello world', 'xSummary'])
      expect(output).to include('Cases in change log: 2', 'Dry run only')
    end

    it 'puts the old blurbs back with APPLY=1' do
      output = with_env('APPLY' => '1', 'LOG' => log_path) do
        invoke_task('cases:restore_blurb_html')
      end

      expect(blurbs).to eq(
        ['Plain text blurb with no tags.', '<p>Hello <b>world</b></p>', '<script>x</script>Summary']
      )
      expect(output).to include('Restored 2 cases. Skipped 0 cases')
    end

    it 'does not overwrite a blurb edited after the cleanup' do
      second_html_case.update_columns(blurb: 'Newer editor text')

      output = with_env('APPLY' => '1', 'LOG' => log_path) do
        invoke_task('cases:restore_blurb_html')
      end

      expect(html_case.reload.blurb).to eq('<p>Hello <b>world</b></p>')
      expect(second_html_case.reload.blurb).to eq('Newer editor text')
      expect(output).to include('Restored 1 case. Skipped 1 case changed since the cleanup.')
    end
  end
end
