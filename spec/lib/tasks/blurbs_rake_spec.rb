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
    record.update_columns(blurb: '<em>x</em>Summary')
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
        ['Plain text blurb with no tags.', '<p>Hello <b>world</b></p>', '<em>x</em>Summary']
      )
      expect(output).to include('Cases with HTML in blurb: 2')
      expect(output).to include(html_case.id.to_s, html_case.slug)
      expect(output).to include(second_html_case.id.to_s, second_html_case.slug)
      expect(output).to include('Dry run only')
      expect(File.exist?(log_path)).to be(false)
    end
  end

  context 'when the cleaned text is over the length limit' do
    it 'says in the dry run that the text will be cut' do
      html_case.update_columns(blurb: "<p>#{'a' * 600}</p>")

      output = invoke_task

      expect(output).to include('(cut to 500 characters)')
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
        { 'id' => second_html_case.id, 'old_blurb' => '<em>x</em>Summary',
          'new_blurb' => 'xSummary' }
      )
    end

    it 'does nothing on a second run' do
      invoke_task
      expect(blurbs).to eq(['Plain text blurb with no tags.', 'Hello world', 'xSummary'])

      output = nil
      expect { output = invoke_task }.not_to(change { blurbs })
      expect(output).to include('Cases with HTML in blurb: 0', 'Updated 0 cases')
      expect(File.readlines(log_path).size).to eq(2)
    end

    it 'changes nothing when the change log already exists and there is work to do' do
      File.write(log_path, "earlier run\n")

      expect { invoke_task }.to raise_error(SystemExit).and output(/already exists/).to_stderr
      expect(blurbs).to eq(
        ['Plain text blurb with no tags.', '<p>Hello <b>world</b></p>', '<em>x</em>Summary']
      )
      expect(File.read(log_path)).to eq("earlier run\n")
    end

    it 'leaves a blurb with only tags for an editor' do
      html_case.update_columns(blurb: '<p> &nbsp; </p>')

      output = invoke_task

      expect(html_case.reload.blurb).to eq('<p> &nbsp; </p>')
      expect(output).to include('left for an editor: no text would be left')
      expect(output).to include('Updated 1 case.', 'Left 1 case for an editor.')
    end

    it 'leaves a blurb whose text would still look like HTML for an editor' do
      html_case.update_columns(blurb: '<p>&lt;b&gt;Hello&lt;/b&gt;</p>')

      output = invoke_task

      expect(html_case.reload.blurb).to eq('<p>&lt;b&gt;Hello&lt;/b&gt;</p>')
      expect(output).to include('left for an editor: the text left would still look like HTML')
    end

    it 'does not treat comparison signs or bracketed addresses as HTML' do
      html_case.update_columns(blurb: '2 < 3 & 5 > 4')
      second_html_case.update_columns(blurb: 'Write to <name@example.org>')

      output = invoke_task

      expect(html_case.reload.blurb).to eq('2 < 3 & 5 > 4')
      expect(second_html_case.reload.blurb).to eq('Write to <name@example.org>')
      expect(output).to include('Cases with HTML in blurb: 0')
    end

    it 'stores characters rather than entities' do
      html_case.update_columns(blurb: '<p>AT&amp;T says 2 &lt; 3</p>')

      invoke_task

      expect(html_case.reload.blurb).to eq('AT&T says 2 < 3')
    end

    it 'keeps words apart where paragraphs, line breaks and lists were' do
      html_case.update_columns(blurb: '<p>First sentence.</p><p>Second one</p>')
      second_html_case.update_columns(blurb: 'one<br>two<ul><li>three</li><li>four</li></ul>')

      invoke_task

      expect(html_case.reload.blurb).to eq('First sentence. Second one')
      expect(second_html_case.reload.blurb).to eq('one two three four')
    end

    it 'does not split a word at an inline tag' do
      html_case.update_columns(blurb: '<p>un<b>believ</b>able</p>')

      invoke_task

      expect(html_case.reload.blurb).to eq('unbelievable')
    end

    it 'applies the length limit to characters, not to entities' do
      # Over the limit as stored, under it once the entities are characters.
      html_case.update_columns(blurb: "<p>#{'a&nbsp;' * 100}</p>")

      invoke_task

      expect(html_case.reload.blurb).to eq(('a ' * 100).strip)
    end

    it 'removes ordinary tags that carry quoted attributes' do
      html_case.update_columns(
        blurb: %(<div class="x"><a href='https://example.org/?a=1'>Link</a><br/>Two</div>)
      )

      invoke_task

      expect(html_case.reload.blurb).to eq('Link Two')
    end

    {
      'a bracketed address inside a paragraph' => '<p>Call <name@example.org> for details</p>',
      'a bracketed marker' => 'Victim <REDACTED> died',
      'comparison signs that look like a tag' => 'a<b and c>d',
      'an unfinished comment' => '<p>Hi<!-- unfinished end',
      'a style block' => '<p>Smith</p><style>body {color:red}</style>',
      'a script' => '<script>x</script>Summary',
      'a placeholder that looks like a tag' => '<p>Officer <A> and others</p>',
      'a tag that is never closed' => '<p>First',
      'tags closed out of order' => '<b><i>word</b></i>',
      'an attribute without quotes' => '<p class=x>Hello</p>'
    }.each do |name, blurb|
      it "leaves #{name} for an editor" do
        html_case.update_columns(blurb: blurb)

        output = invoke_task

        expect(html_case.reload.blurb).to eq(blurb)
        expect(output).to include('left for an editor: it holds more than ordinary formatting')
      end
    end

    it 'leaves a blurb whose words the next save would remove' do
      blurb = '<p>Mail &lt;name@example.org&gt; today</p>'
      html_case.update_columns(blurb: blurb)

      output = invoke_task

      expect(html_case.reload.blurb).to eq(blurb)
      expect(output).to include('the next save in the app would remove words')
    end

    it 'leaves a blurb the app could not save again' do
      blurb = "<p>#{'&amp;' * 600}</p>"
      html_case.update_columns(blurb: blurb)

      output = invoke_task

      expect(html_case.reload.blurb).to eq(blurb)
      expect(output).to include('too long once stored')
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

    it 'keeps a skipped row out of the log, so restore leaves it alone' do
      affected = BlurbHtmlStripper.affected_cases
      # The editor makes the same cleanup by hand after the scan.
      html_case.update_columns(blurb: 'Hello world')

      BlurbHtmlStripper.apply!(affected, log_path: log_path)
      BlurbHtmlStripper.restore!(BlurbHtmlStripper.read_log(log_path))

      expect(html_case.reload.blurb).to eq('Hello world')
      expect(second_html_case.reload.blurb).to eq('<em>x</em>Summary')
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
        ['Plain text blurb with no tags.', '<p>Hello <b>world</b></p>', '<em>x</em>Summary']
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
