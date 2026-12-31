# frozen_string_literal: true

require 'rails_helper'

# A hidden or removed photo must not show on the case page, its search card,
# the edit page or the history page.
RSpec.describe 'Case photo status', type: :request do
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:reviewed_case) do
    create(:case, title: 'Sample reviewed case', default_avatar_url: portrait,
                  portrait_creator: 'Jane Photographer')
  end
  let(:upload_case) do
    create(:case, title: 'Sample upload case',
                  avatar: Rack::Test::UploadedFile.new(
                    Rails.root.join('spec/fixtures/files/portrait.png'), 'image/png'
                  ))
  end

  def pages_for(this_case)
    [case_path(this_case), search_path(query: this_case.title)].map do |path|
      get path
      expect(response).to have_http_status(:ok)
      response.body
    end
  end

  [nil, 'shown'].each do |status|
    it "shows the photo and credit when the photo status is #{status.inspect}" do
      reviewed_case.update!(photo_status: status)
      upload_case.update!(photo_status: status)

      case_page, search_page = pages_for(reviewed_case)
      expect(case_page).to include(portrait, 'Jane Photographer')
      expect(search_page).to include(portrait)
      expect(pages_for(upload_case)).to all(include('large_avatar_portrait.png'))
    end
  end

  %w[hidden removed].each do |status|
    it "shows the placeholder and no photo or credit when the photo is #{status}" do
      reviewed_case.update!(photo_status: status)
      upload_case.update!(photo_status: status)

      pages = pages_for(reviewed_case) + pages_for(upload_case)

      expect(pages).to all(include('default-user-icon'))
      pages.each do |page|
        expect(page).not_to include(portrait, 'Jane Photographer', 'large_avatar_portrait.png')
      end
    end
  end

  describe 'the signed-in edit page' do
    before { sign_in create(:user) }

    def edit_page
      get edit_case_path(upload_case)
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body)
    end

    [nil, 'shown'].each do |status|
      it "shows the upload when the photo status is #{status.inspect}" do
        upload_case.update!(photo_status: status)

        expect(edit_page.css('img[src*="medium_avatar_portrait.png"]')).not_to be_empty
        expect(response.body).not_to include('hidden or removed in review')
      end
    end

    %w[hidden removed].each do |status|
      it "shows the placeholder and can still delete the upload when the photo is #{status}" do
        upload_case.update!(photo_status: status)

        page = edit_page

        expect(response.body).to include('hidden or removed in review', 'default-user-icon')
        expect(response.body)
          .not_to include('avatar_portrait.png', "uploads/case/avatar/#{upload_case.id}/")
        expect(page.at_css('input[type="checkbox"][name="case[remove_avatar]"]')).not_to be_nil
        expect(page.at_css('label[for="case_remove_avatar"]').text).to eq('Delete the uploaded image')
      end

      it "deletes the upload from the edit form when the photo is #{status}" do
        upload_case.update!(photo_status: status)

        patch case_path(upload_case), params: {
          case: { remove_avatar: '1', summary: 'Delete the upload', date: upload_case.date.to_s }
        }

        expect(response).to have_http_status(:found)
        expect(upload_case.reload.avatar?).to be(false)
        expect(upload_case.photo_status).to eq(status)
      end
    end
  end

  describe 'the public history page', :versioning do
    let(:rights) { 'https://creativecommons.org/licenses/by/4.0/' }
    let(:details) { ['Sample Portrait Title', 'CC BY 4.0', rights] }

    let(:hit) do
      FriendlyPhotos::Hit.new(
        source: 'wikipedia', title: 'Sample Portrait Title', image_url: portrait,
        page_url: 'https://en.wikipedia.org/wiki/Jane_Doe', license: 'CC BY 4.0',
        license_url: rights, author: 'Jane Photographer', description: '', likely_mugshot: false
      )
    end

    before { FriendlyPhotoAttacher.new(record: reviewed_case, hit: hit).call }

    def history_summaries
      get cases_history_path(reviewed_case)
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body).css('pre').map(&:text)
    end

    def rechoose_the_saved_portrait
      FriendlyPhotoAttacher.new(record: reviewed_case.reload, hit: hit).call
      expect(reviewed_case.versions.reorder(id: :desc).first.changeset.to_h).to be_empty
    end

    def expect_details_withheld
      summaries = history_summaries

      expect(summaries).to include(CasesHelper::WITHHELD_PHOTO_HISTORY_COMMENT, 'Added case')
      expect(response.body).not_to include(*details)
    end

    [nil, 'shown'].each do |status|
      it "names the chosen photo when the photo status is #{status.inspect}" do
        reviewed_case.update_columns(photo_status: status)

        expect(history_summaries.join).to include(*details)
      end
    end

    %w[hidden removed].each do |status|
      it "leaves the photo details out when the photo is #{status}, and keeps the record" do
        reviewed_case.update_columns(photo_status: status)

        expect_details_withheld
        stored = reviewed_case.versions.where(event: CaseVersion::PHOTO_CHOICE_EVENT).pick(:comment)
        expect(stored).to include(*details)
      end

      it "also leaves them out of an older photo-choice row when the photo is #{status}" do
        reviewed_case.versions.where(event: CaseVersion::PHOTO_CHOICE_EVENT)
                     .update_all(event: 'update')
        reviewed_case.update_columns(photo_status: status)

        expect_details_withheld
      end

      it "also leaves them out of an older row for a re-chosen photo when the photo is #{status}" do
        rechoose_the_saved_portrait
        reviewed_case.versions.where(event: CaseVersion::PHOTO_CHOICE_EVENT)
                     .update_all(event: 'update')
        reviewed_case.update_columns(photo_status: status)

        expect_details_withheld
      end

      it "keeps a typed summary worded exactly like a photo choice when the photo is #{status}" do
        summary = "Applied reviewed profile picture 'Old photo' (added by hand)."
        reviewed_case.update!(overview: 'New overview', summary: summary)
        reviewed_case.update_columns(photo_status: status)

        expect(history_summaries).to include(summary)
      end

      it "keeps an ordinary summary that starts the same way when the photo is #{status}" do
        summary = 'Applied reviewed profile picture guidelines to the text and fixed the date.'
        reviewed_case.update!(overview: 'New overview', summary: summary)
        reviewed_case.update_columns(photo_status: status)

        expect(history_summaries).to include(summary)
      end
    end

    describe 'the follower email after a save that changes only the edit summary' do
      let(:editor) { create(:user, name: 'Sample Editor') }
      let(:follower) { create(:user, name: 'Sample Follower') }

      before do
        follower.follow(reviewed_case)
        sign_in editor
        reviewed_case.versions.update_all(whodunnit: editor.id.to_s)
        ActionMailer::Base.deliveries.clear
      end

      def emailed_after_summary_save
        expect do
          patch case_path(reviewed_case),
                params: { case: { summary: 'Fixed a typo', date: reviewed_case.date.to_s } }
        end.not_to(change { reviewed_case.versions.count })

        expect(ActionMailer::Base.deliveries.map(&:to)).to eq([[follower.email]])
        Nokogiri::HTML(ActionMailer::Base.deliveries.last.body.decoded).text
      end

      def stored_choice
        reviewed_case.versions.reorder(id: :desc).pick(:comment)
      end

      [nil, 'shown'].each do |status|
        it "quotes the photo choice when the photo status is #{status.inspect}" do
          reviewed_case.update_columns(photo_status: status)

          expect(emailed_after_summary_save).to include(stored_choice, *details)
        end
      end

      %w[hidden removed].each do |status|
        %w[photo_choice update].each do |event|
          it "leaves the photo details out when the photo is #{status} (#{event} row)" do
            reviewed_case.versions.where(event: CaseVersion::PHOTO_CHOICE_EVENT)
                         .update_all(event: event)
            reviewed_case.update_columns(photo_status: status)
            stored = stored_choice

            email = emailed_after_summary_save

            expect(email).to include(CasesHelper::WITHHELD_PHOTO_HISTORY_COMMENT)
            expect(email).not_to include('Jane Photographer', *details)
            expect(stored_choice).to eq(stored)
            expect(stored).to include(*details)
          end
        end

        ['Rewrote the overview',
         "Applied reviewed profile picture 'Old photo' (added by hand)."].each do |summary|
          it "quotes the typed summary #{summary.inspect} when the photo is #{status}" do
            reviewed_case.update_columns(photo_status: status)

            patch case_path(reviewed_case),
                  params: { case: { overview: 'New overview', summary: summary,
                                    date: reviewed_case.date.to_s } }

            email = Nokogiri::HTML(ActionMailer::Base.deliveries.last.body.decoded).text
            expect(email).to include(%(says: "#{summary}"))
          end
        end
      end
    end
  end
end
