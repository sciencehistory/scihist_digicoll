require 'rails_helper'

describe DownloadsController do
  let(:faked_download_url) { "http://test.host/faked_download_url" }
  # We're not actually using S3 in test, but we want to make sure
  # we're sending the right params to S3 url generation.
  # So we mock it out.
  #
  # This does run the risk that if we send keys that don't do what we
  # assume for real S3, we're not going to catch it in tests.
  # But we haven't figured out a better way for now.
  before do
    @received_s3_url_args = []

    allow_any_instance_of(Shrine::UploadedFile).to receive(:url) do |**args|
      @received_s3_url_args << args
      faked_download_url
    end
  end


  describe "#original" do
    let(:file_category) { "image" }

    describe "non-existing ID" do
      it "raises not found" do
        expect {
          get :original, params: { asset_id: "no_such_id", file_category: file_category }
        }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "no access asset" do
      let(:asset) { create(:asset, published: false) }
      it "redirects to login page" do
        get :original, params: { asset_id: asset, file_category: file_category }
        expect(response).to redirect_to root_path
      end
    end

    describe "by-request only asset" do
      let(:work) { create(:oral_history_work, :available_by_request, published: true) }
      let(:asset) { work.members.find { |m| m.oh_available_by_request? } }

      describe "with permission, when logged in" do
        let!(:approved_request) { create(:oral_history_request, work: work, delivery_status: "approved") }

        before do
          # mock signed-in OH requester
          sign_in approved_request.patron
        end

        it "returns redirect to file" do
          get :original, params: { asset_id: asset, file_category: file_category }
          expect(response.status).to eq 302
          expect(response).not_to redirect_to(root_path)
          expect(response.location).to eq faked_download_url
        end
      end

      describe "logged in, but no request" do
        let(:patron) { create(:patron) }
        before do
          # mock signed-in OH requester
          sign_in patron
        end

        it "redirects to login page" do
          get :original, params: { asset_id: asset, file_category: file_category }
          expect(response).to redirect_to root_path
        end
      end

      describe "automatic_request work, logged in with no request" do
        let(:work) { create(:oral_history_work, :available_by_request, published: true, availability_mode: :automatic_request) }
        let(:patron) { create(:patron) }
        before { sign_in patron }

        it "returns redirect to file" do
          get :original, params: { asset_id: asset, file_category: file_category }
          expect(response.location).to eq faked_download_url
        end

        it "refuses unconfirmed patron" do
          patron.update!(confirmed_at: nil)
          get :original, params: { asset_id: asset, file_category: file_category }
          expect(response).to redirect_to root_path
        end
      end

      describe "direct work, by-request flagged asset" do
        let(:work) { create(:oral_history_work, :available_by_request, published: true, availability_mode: :direct) }
        before { sign_in create(:patron) }

        it "refuses unpublished asset with stale by-request flag" do
          get :original, params: { asset_id: asset, file_category: file_category }
          expect(response).to redirect_to root_path
        end
      end
    end

    describe "non-promoted file" do
      let(:asset) { create(:asset_with_inline_promoted_file, :non_promoted_file) }

      it "does not give access" do
        expect {
          get :original, params: { asset_id: asset, file_category: file_category }
        }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "good file" do
      let(:asset) { create(:asset_with_faked_file,
                           faked_derivatives: {},
                           position: 12,
                           parent: create(:work, title: "Plastics make the package Dow makes the plastics"))
      }
      let(:expected_filename) {
        "plastics_make_the_#{asset.parent.friendlier_id}_#{asset.position}_#{asset.friendlier_id}.jpeg"
      }

      it "returns redirect" do
        get :original, params: { asset_id: asset, file_category: file_category }

        expect(response.status).to eq 302 # temporary redirect

        expect(@received_s3_url_args.length).to eq 1
        s3_url_args = @received_s3_url_args.first

        expect(s3_url_args[:response_content_type]).to eq asset.content_type
        expect(s3_url_args[:expires_in]).to eq DownloadsController::URL_EXPIRES_IN

        expect(s3_url_args[:response_content_disposition]).to start_with("attachment;")
        expect(s3_url_args[:response_content_disposition]).to include(expected_filename)
      end

      it "uses disposition inline when specified" do
        get :original, params: { asset_id: asset, disposition: "inline", file_category: file_category }

        expect(response.status).to eq 302 # temporary redirect

        expect(@received_s3_url_args.length).to eq 1
        s3_url_args = @received_s3_url_args.first

        expect(s3_url_args[:response_content_disposition]).to start_with("inline;")
        expect(s3_url_args[:response_content_disposition]).to include(expected_filename)
      end
    end
  end


  describe "#derivative" do
    describe "non-existing ID" do
      it "raises not found" do
        expect {
          get :derivative, params: { asset_id: "no_such_id", derivative_key: "thumb_mini" }
        }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "no access asset" do
      let(:asset) { create(:asset, published: false) }
      it "redirects to login page" do
        get :derivative, params: { asset_id: asset, derivative_key: "thumb_mini" }
        expect(response).to redirect_to root_path
      end
    end

    describe "derivative does not exist" do
      let(:asset) { create(:asset_with_faked_file, faked_derivatives: {}) }

      it "raises not found" do
        expect {
          get :derivative, params: { asset_id: asset, derivative_key: "thumb_mini" }
        }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "by-request only asset" do
      let(:work) { create(:oral_history_work, :available_by_request_flac, published: true) }
      let!(:asset) { work.members.find { |m| m.oh_available_by_request? && m.content_type == "audio/flac" } }

      describe "with permission, when logged in" do
        let!(:approved_request) { create(:oral_history_request, work: work, delivery_status: "approved") }

        before do
          # mock signed-in OH requester
          sign_in approved_request.patron
        end

        it "returns redirect to file" do
          get :derivative, params: { asset_id: asset, derivative_key: asset.file_derivatives.keys.first }
          expect(response.status).to eq 302
          expect(response).not_to redirect_to root_path
          expect(response.location).to eq faked_download_url
        end
      end

      describe "logged in, but no request" do
        let(:patron) { create(:patron) }
        before do
          # mock signed-in OH requester
          sign_in patron
        end

        it "redirects to login page" do
          get :derivative, params: { asset_id: asset, derivative_key: asset.file_derivatives.keys.first }
          expect(response).to redirect_to root_path
        end
      end
    end

    describe "good derivative" do
      let(:asset) { create(:asset_with_faked_file,
                           faked_derivatives: { :thumb_mini => build(:stored_uploaded_file, content_type: "image/jpeg") },
                           position: 12,
                           parent: create(:work, title: "Plastics make the package Dow makes the plastics"))
      }
      let(:derivative_key) { "thumb_mini"}
      let(:expected_filename) {
        # note it's jpeg not png for the derivative
        "plastics_make_the_#{asset.parent.friendlier_id}_#{asset.position}_#{asset.friendlier_id}_thumb_mini.jpeg"
      }

      it "redirects to asset with good filename" do
        get :derivative, params: { asset_id: asset, derivative_key: derivative_key }

        expect(response.status).to eq 302 # temporary redirect

        expect(@received_s3_url_args.length).to eq 1
        s3_url_args = @received_s3_url_args.first

        expect(s3_url_args[:response_content_disposition]).to start_with("attachment;")
        expect(s3_url_args[:response_content_disposition]).to include(expected_filename)
      end
    end
  end

  describe "#transcript_pdf" do
    let(:work) { create(:oral_history_work, :public_files) }
    let(:pdf_asset) { work.members.find_by_role(:transcript) }

    it "redirects to inline asset view of oral history PDF transcript" do
      get :transcript_pdf, params: { work_id: work.friendlier_id }
      expect(response).to redirect_to(download_path("pdf", pdf_asset, disposition: :inline))
    end

    describe "non-existing work ID" do
      it "raises not found" do
        expect {
          get :transcript_pdf, params: { work_id: "no_such_id" }
        }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "with no PDF attached" do
      let(:work) { create(:oral_history_work) }

      it "404s" do
        expect {
          get :transcript_pdf, params: { work_id: work.friendlier_id }
        }.to raise_error(ActionController::RoutingError)
      end
    end

    describe "with anchor_page param" do
      it "redirects to url with page anchor" do
        get :transcript_pdf, params: { work_id: work.friendlier_id, anchor_page: "9" }
        expect(response).to redirect_to %r{#page=9\Z}
      end
    end
  end

  describe "#transcript_html" do
    describe "no transcript" do
      let(:asset) { create(:asset_with_faked_file, published: true) }

      it "raises NotFound" do
        expect {
          get :transcript_html, params: { asset_id: asset }
        }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "asr transcript but toggled off" do
      let(:asset) { create(:asset_with_faked_file, :asr_vtt, published: true, audio_asr_enabled: false) }

      it "raises NotFound" do
        expect {
          get :transcript_html, params: { asset_id: asset }
        }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    describe "good asr" do
      let(:asset) { create(:asset_with_faked_file, :asr_vtt, parent: create(:video_work), published: true) }
      render_views

      it "renders" do
        get :transcript_html, params: { asset_id: asset }

        expect(response.status).to eq 200

        expect(response.body).to include(asset.parent.title)

        page_text = Nokogiri::HTML(response.body).text.gsub(/\s+/, ' ')
        vtt_text = OralHistoryContent::OhmsXml::VttTranscript.new(asset.webvtt_str).transcript_text.gsub(/\s+/, ' ')

        expect(page_text).to include(vtt_text)
      end
    end


    describe "corrected vtt" do
      render_views

      let(:asset) { create(:asset_with_faked_file, :asr_vtt, :corrected_vtt, parent: create(:video_work), published: true) }

      it "renders" do
        get :transcript_html, params: { asset_id: asset }

        expect(response.status).to eq 200

        expect(response.body).to include(asset.parent.title)

        page_text = Nokogiri::HTML(response.body).text.gsub(/\s+/, ' ')
        vtt_text = OralHistoryContent::OhmsXml::VttTranscript.new(asset.corrected_webvtt_str).transcript_text.gsub(/\s+/, ' ')

        expect(page_text).to include(vtt_text)
      end
    end
  end
end
