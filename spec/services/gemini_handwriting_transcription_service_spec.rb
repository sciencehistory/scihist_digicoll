require 'rails_helper'

describe GeminiHandwritingTranscriptionService do
  let(:sample_transcripts) do
    [
      "Decr 17/74\n\nDear Cousin James,\n\nHave\nyou received the \"Iron Age\"?\n",
      "tried to write more\nmonday eve'\nCharles came home today.",
      "Nile & was delighted with his\nEuropean trip.\nGood night and God bless you\nYour dear Cousin\nMary A. Post.\n\nProf' Booth."
    ]
  end

  let(:asset_attribute_for_transcript) { :handwriting_transcription }

  let(:assets) { [asset1, asset2, asset3] }
  let(:asset1) { build_tiff_asset(position: 1) }
  let(:asset2) { build_tiff_asset(position: 2) }
  let(:asset3) { build_tiff_asset(position: 3) }

  let(:work) do
    create(
      :public_work,
      description: "A three-page handwritten family letter.",
      members: assets
    )
  end

  let(:service) { described_class.new(work: work) }

  let(:staged_images) { service.send(:stage_images, tmpdir) }

  let(:pages) do
    pages_for(staged_images.map { |image| image.fetch(:filename) })
  end

  before do
    allow(ScihistDigicoll::Env).to receive(:lookup).and_call_original

    allow(ScihistDigicoll::Env)
      .to receive(:lookup)
      .with("gemini_model")
      .and_return("gemini-test-model")

    allow(ScihistDigicoll::Env)
      .to receive(:lookup)
      .with("gemini_api_key")
      .and_return("gemini-test-api-key")
  end

  after do
    if @tmpdir && File.exist?(@tmpdir)
      FileUtils.remove_entry(@tmpdir)
    end
  end

  describe "#add_transcription!" do
    it "stages the work, sends it to the adapter, and attaches returned transcripts" do
      allow(service).to receive(:request_transcription) do |images|
        filenames = images.map { |image| image.fetch(:filename) }

        gemini_response(text: JSON.generate("pages" => pages_for(filenames)))
      end

      service.add_transcription!

      expect(service).to have_received(:request_transcription).once

      expect(work.reload.handwriting_transcription_request).to be_success

      expect(assets.map { |asset| asset.reload.public_send(asset_attribute_for_transcript) })
        .to eq(sample_transcripts)
    end

    it "keeps Gemini's general feedback, and its page notes labelled by asset, in page order" do
      allow(service).to receive(:request_transcription) do |images|
        pages = pages_for(images.map { |image| image.fetch(:filename) })
        pages[0]["page_notes"] = ""
        pages[1]["page_notes"] = "A diagram at the bottom was omitted."
        pages[2]["page_notes"] = "Smudged."

        gemini_response(text: JSON.generate("general_feedback" => "Mostly legible.", "pages" => pages))
      end

      service.add_transcription!

      request = work.reload.handwriting_transcription_request
      expect(request.general_feedback).to eq "Mostly legible."
      expect(request.page_notes).to eq([
        { "friendlier_id" => asset2.friendlier_id, "note" => "A diagram at the bottom was omitted." },
        { "friendlier_id" => asset3.friendlier_id, "note" => "Smudged." }
      ])
    end

    it "stores no notes when Gemini sends none" do
      allow(service).to receive(:request_transcription) do |images|
        gemini_response(text: JSON.generate("pages" => pages_for(images.map { |image| image.fetch(:filename) })))
      end

      service.add_transcription!

      request = work.reload.handwriting_transcription_request
      expect(request.general_feedback).to be_nil
      expect(request.page_notes).to be_nil
    end

    it "records start_time when the request is started" do
      allow(service).to receive(:request_transcription) do |images|
        gemini_response(text: JSON.generate("pages" => pages_for(images.map { |image| image.fetch(:filename) })))
      end

      now = Time.current
      travel_to(now) do
        service.add_transcription!
      end

      expect(work.reload.handwriting_transcription_request.start_time).to be_within(1.second).of(now)
    end
  end

  describe "#queue_transcription!", queue_adapter: :test do
    it "records a queued request, and enqueues the job" do
      service.queue_transcription!

      expect(work.reload.handwriting_transcription_request).to have_attributes(status: "queued", pending?: true)
      expect(HandwritingTranscriptionJob).to have_been_enqueued.with(work)
    end

    it "replaces any previous request, forgetting its error and start_time" do
      work.update!(handwriting_transcription_request: { status: "failure", error: "Gemini was down", start_time: 1.day.ago })

      service.queue_transcription!

      request = work.reload.handwriting_transcription_request
      expect(request.status).to eq "queued"
      expect(request.error).to be_nil
      expect(request.start_time).to be_nil
    end
  end

  describe "#remove_transcription!" do
    let(:child_work) { create(:public_work) }
    let(:work) do
      create(
        :public_work,
        description: "A three-page handwritten family letter.",
        members: assets + [child_work]
      )
    end

    before do
      assets.each_with_index do |asset, index|
        asset.update!(handwriting_transcription: sample_transcripts[index], transcription: "by a person #{index}")
      end
      work.update!(handwriting_transcription_request: Work::HandwritingTranscriptionRequest.new(status: "success"))
    end

    it "removes the handwriting transcription from every asset, and nothing else", queue_adapter: :test do
      service.remove_transcription!

      expect(assets.map { |asset| asset.reload.handwriting_transcription }).to all(be_nil)
      expect(assets.map { |asset| asset.reload.transcription }).to eq(["by a person 0", "by a person 1", "by a person 2"])
      expect(child_work.reload).to be_present
    end

    it "forgets the state of the request", queue_adapter: :test do
      service.remove_transcription!

      expect(work.reload.handwriting_transcription_request).to be_nil
    end

    it "enqueues a single reindex of the work", queue_adapter: :test do
      expect {
        service.remove_transcription!
      }.to have_enqueued_job(ReindexWorksJob).with([work.id]).once
    end
  end

  describe "#stage_images" do
    it "copies the download derivatives into ordered, asset-specific files" do
      expected_extension = Rack::Mime::MIME_TYPES.key("image/jpeg")

      expect(
        staged_images.map { |image| image.fetch(:asset) }
      ).to eq(assets)

      staged_images.each_with_index do |image, index|
        asset = assets.fetch(index)

        expect(image.fetch(:filename)).to eq(
          "#{format('%04d', index + 1)}-" \
            "#{asset.friendlier_id}#{expected_extension}"
        )

        expect(File.exist?(image.fetch(:path))).to be(true)

        expect(File.size(image.fetch(:path))).to eq(
          asset.file_derivatives.fetch(:download_large).size
        )

        expect(image.fetch(:mime_type)).to eq("image/jpeg")
      end
    end

    it "records failure, and re-raises, if an image can't be downloaded" do
      allow_any_instance_of(Shrine::UploadedFile).to receive(:to_io).and_raise(Errno::ENOENT, "missing file")

      expect {
        staged_images
      }.to raise_error(Errno::ENOENT)

      expect(work.reload.handwriting_transcription_request).to have_attributes(
        status: "failure",
        error: a_string_including("Could not stage images to send to Gemini")
      )
    end
  end

  describe "#gemini_client" do
    it "sets the Gemini API key as a request header" do
      client = service.send(:gemini_client)
      expect(client.default_options.headers["x-goog-api-key"]).to eq("gemini-test-api-key")
    end
  end

  describe "#request_transcription" do
    it "posts the built request body to the model's generateContent endpoint" do
      request_body = { some: "request body" }
      allow(GeminiContentRequestBuilder).to receive(:new)
        .with(staged_images: staged_images, work_description: work.description)
        .and_return(instance_double(GeminiContentRequestBuilder, call: request_body))

      response = gemini_response(text: "{}")

      expect(service.send(:gemini_client)).to receive(:post).with(
        "https://generativelanguage.googleapis.com/v1beta/models/gemini-test-model:generateContent",
        json: request_body
      ).and_return(response)

      expect(
        service.send(:request_transcription, staged_images)
      ).to eq(response)
    end

    it "records status on the work before invoking the adapter" do
      allow(service.send(:gemini_client)).to receive(:post).and_return(gemini_response(text: "{}"))

      service.send(:request_transcription, staged_images)

      expect(work.reload.handwriting_transcription_request.status).to eq("requested")
    end

    describe "provenance" do
      before do
        allow(service.send(:gemini_client)).to receive(:post).and_return(gemini_response(text: "{}"))
        allow(ENV).to receive(:[]).and_call_original
        allow(ENV).to receive(:[]).with("SOURCE_VERSION").and_return(source_version)
      end

      describe "with SOURCE_VERSION set" do
        let(:source_version) { "mock_git_sha" }

        it "records the Gemini model and the source version" do
          service.send(:request_transcription, staged_images)

          request = work.reload.handwriting_transcription_request
          expect(request.gemini_model).to eq "gemini-test-model"
          expect(request.source_version).to eq "mock_git_sha"
          expect(request.source_fingerprint).to eq service.source_fingerprint
        end
      end

      describe "without SOURCE_VERSION" do
        let(:source_version) { nil }

        it "records the Gemini model, and no source version" do
          service.send(:request_transcription, staged_images)

          request = work.reload.handwriting_transcription_request
          expect(request.gemini_model).to eq "gemini-test-model"
          expect(request.source_version).to be_nil
        end
      end
    end

    it "records failure, and raises, without contacting Gemini, if an image has no checksum" do
      staged_images # stage first, so the checksum is only missing for the request
      remove_sha512(asset2)
      fresh_service = described_class.new(work: work.reload)
      allow(fresh_service.send(:gemini_client)).to receive(:post)

      expect {
        fresh_service.send(:request_transcription, staged_images)
      }.to raise_error(described_class::MissingChecksumError, /missing its sha512/)

      expect(fresh_service.send(:gemini_client)).not_to have_received(:post)
      request = work.reload.handwriting_transcription_request
      expect(request).to be_failure
      expect(request.error).to match(/missing its sha512/)
    end

    it "raises AdapterError when Gemini can't be reached at all" do
      allow(service.send(:gemini_client)).to receive(:post).and_raise(HTTP::TimeoutError.new("timed out"))

      expect {
        service.send(:request_transcription, staged_images)
      }.to raise_error(described_class::AdapterError, /Could not reach Gemini/)

      request_state = work.reload.handwriting_transcription_request

      expect(request_state.status).to eq("failure")
      expect(request_state.error).to include("Could not reach Gemini")
    end
  end

  describe "#source_fingerprint" do
    def fingerprint_now
      described_class.new(work: work.reload).source_fingerprint
    end

    it "is a hash of the images' original checksums, in page order" do
      expect(service.source_fingerprint).to eq Digest::MD5.hexdigest(assets.map(&:sha512).join)
    end

    it "doesn't change when the work's metadata changes" do
      original = fingerprint_now
      work.update!(description: "A different description")
      expect(fingerprint_now).to eq original
    end

    it "changes when the images are reordered" do
      original = fingerprint_now
      asset1.update_column(:position, 4)
      expect(fingerprint_now).not_to eq original
    end

    it "changes when an image is replaced" do
      original = fingerprint_now
      asset2.update_column(:file_data, asset2.file_data.deep_merge("metadata" => { "sha512" => "a-new-file" }))
      expect(fingerprint_now).not_to eq original
    end

    it "changes when an image is removed" do
      original = fingerprint_now
      asset3.destroy!
      expect(fingerprint_now).not_to eq original
    end

    it "raises if an image has no checksum" do
      remove_sha512(asset2)
      expect { fingerprint_now }.to raise_error(described_class::MissingChecksumError)
    end
  end

  describe "#process_results" do
    it "processes a successful adapter response and persists all transcripts" do
      service.send(
        :process_results,
        response: gemini_response(text: JSON.generate("pages" => pages)),
        staged_images: staged_images
      )

      expect(assets.map { |asset| asset.reload.public_send(asset_attribute_for_transcript) })
        .to eq(sample_transcripts)
    end
  end

  # we use webmock on the Solr connection as a way to test "did indexing get triggered?"
  describe "reindexing", indexable_callbacks: true do
    let(:solr_update_url_regex) { /^#{Regexp.escape(ScihistDigicoll::Env.lookup!(:solr_url) + "/update/json")}/ }

    before do
      stub_request(:any, solr_update_url_regex)

      # create our fixtures, and forget the Solr updates that caused. Reload
      # the work, so it doesn't hold on to the factory's copies of its members.
      staged_images
      work.reload
      WebMock.reset_executed_requests!
    end

    it "reindexes the work, in one batch, including the new transcripts" do
      service.send(
        :process_results,
        response: gemini_response(text: JSON.generate("pages" => pages)),
        staged_images: staged_images
      )

      expect(WebMock).to have_requested(:post, solr_update_url_regex).once.with { |request|
        request.body.include?("Dear Cousin James")
      }
    end

    # The status updates save (and so reindex) the work before the transcripts are attached,
    # which used to leave it holding a stale, transcript-less list of members to index.
    it "indexes every page's new transcript during a full transcription" do
      allow(service).to receive(:request_transcription) do |images|
        gemini_response(text: JSON.generate("pages" => pages_for(images.map { |image| image.fetch(:filename) })))
      end

      service.add_transcription!

      expect(WebMock).to have_requested(:post, solr_update_url_regex).at_least_once.with { |request|
        ["Dear Cousin James", "Charles came home today.", "Mary A. Post."].all? { |text| request.body.include?(text) }
      }
    end
  end

  describe "#validate_adapter_result!" do
    it "accepts a successful, non-empty adapter response" do
      expect {
        service.send(
          :validate_adapter_result!,
          gemini_response(text: JSON.generate("pages" => []))
        )
      }.not_to raise_error
    end

    it "raises AdapterError when Gemini returns a non-success HTTP status" do
      expect {
        service.send(
          :validate_adapter_result!,
          gemini_response(status_code: 500, error_message: "Internal error, sorry")
        )
      }.to raise_error(
        described_class::AdapterError,
        "Gemini transcription failed with HTTP status 500: Internal error, sorry"
      )
    end
  end

  describe "#extract_generated_text!" do
    it "returns the model's generated text" do
      expect(
        service.send(:extract_generated_text!, gemini_response(text: "hello"))
      ).to eq("hello")
    end

    it "raises InvalidResponseError when the response has no text" do
      expect {
        service.send(:extract_generated_text!, gemini_response(text: nil))
      }.to raise_error(described_class::InvalidResponseError, /Gemini returned no transcript \(reason: none given\)/)
    end

    it "reports the reason and the response when Gemini blocks the prompt" do
      envelope = {
        "promptFeedback" => { "blockReason" => "OTHER" },
        "usageMetadata" => { "promptTokenCount" => 1234, "totalTokenCount" => 1234 },
        "modelVersion" => "gemini-test-model",
        "responseId" => "abc123"
      }

      expect {
        service.send(:extract_generated_text!, gemini_response(envelope: envelope))
      }.to raise_error(described_class::InvalidResponseError) { |error|
        expect(error.message).to start_with("Gemini returned no transcript (reason: OTHER).")
        expect(error.message).to include('"responseId":"abc123"')
      }

      request = work.reload.handwriting_transcription_request
      expect(request.status).to eq "failure"
      expect(request.error).to start_with("Gemini returned no transcript (reason: OTHER).")
    end

    it "reports the finish reason when Gemini stops without producing text" do
      envelope = { "candidates" => [{ "finishReason" => "PROHIBITED_CONTENT" }] }

      expect {
        service.send(:extract_generated_text!, gemini_response(envelope: envelope))
      }.to raise_error(described_class::InvalidResponseError, /no transcript \(reason: PROHIBITED_CONTENT\)/)
    end

    it "raises InvalidResponseError when the response envelope isn't valid JSON" do
      response = instance_double(
        HTTP::Response,
        status: instance_double(HTTP::Response::Status, success?: true),
        body: "not json"
      )

      expect {
        service.send(:extract_generated_text!, response)
      }.to raise_error(described_class::InvalidResponseError, /Gemini's response was not valid JSON/)
    end
  end

  describe "#extract_and_validate_pages!" do
    it "returns valid pages whose filenames match the staged images" do
      data = { "pages" => pages }

      expect(
        service.send(
          :extract_and_validate_pages!,
          data,
          staged_images: staged_images
        )
      ).to eq(pages)
    end
  end

  describe "#attach_transcripts!" do
    it "attaches each transcript to the asset identified by its staged filename" do
      service.send(
        :attach_transcripts!,
        pages.reverse,
        staged_images: staged_images
      )

      expect(assets.map { |asset| asset.reload.public_send(asset_attribute_for_transcript) })
        .to eq(sample_transcripts)
    end
  end

  describe "#eligible_assets" do
    it "returns the three TIFF assets in position order" do
      expect(assets.map(&:content_type))
        .to eq(["image/tiff"] * 3)

      expect(service.send(:eligible_assets))
        .to eq(assets)
    end

    describe "with an unpublished asset" do
      let(:asset2) { build_tiff_asset(position: 2).tap { |a| a.update!(published: false) } }

      it "includes it" do
        expect(service.send(:eligible_assets))
          .to eq(assets)
      end
    end
  end

  describe "#process_results regression cases" do
    it "rejects blank stdout" do
      expect_invalid_response(
        " \n\t ",
        message: "Gemini returned no transcript"
      )
    end

    it "rejects malformed JSON" do
      expect_invalid_response(
        '{"pages": [',
        message: "Gemini's response was not valid JSON."
      )
    end

    it "rejects a response with no pages key" do
      expect_invalid_response(
        JSON.generate("general_feedback" => "No pages returned"),
        message: "Gemini response does not contain a pages array"
      )
    end

    it "rejects a pages value that is not an array" do
      expect_invalid_response(
        JSON.generate("pages" => {}),
        message: "Gemini response does not contain a pages array"
      )
    end

    [
      nil,
      "not a page",
      {},
      { "filename" => "page.jpg" },
      { "filename" => "", "transcript" => "Text" },
      { "filename" => "page.jpg", "transcript" => nil },
      { "filename" => "page.jpg", "transcript" => 123 }
    ].each do |invalid_page|
      it "rejects an invalid page entry: #{invalid_page.inspect}" do
        expect_invalid_response(
          JSON.generate("pages" => [invalid_page]),
          message: "Gemini returned an invalid page entry:"
        )
      end
    end

    it "rejects a response that omits a staged page" do
      expect_invalid_response(
        JSON.generate("pages" => pages.first(2)),
        message: "Gemini returned an unexpected set of filenames."
      )
    end

    it "rejects a response containing an unexpected filename" do
      unexpected_pages = pages.map(&:dup)
      unexpected_pages.first["filename"] = "not-a-staged-file.jpg"

      expect_invalid_response(
        JSON.generate("pages" => unexpected_pages),
        message: "Gemini returned an unexpected set of filenames."
      )
    end

    it "rejects duplicate filenames even when the page count matches" do
      duplicate_pages = pages.map(&:dup)
      duplicate_pages.last["filename"] = duplicate_pages.first["filename"]

      expect_invalid_response(
        JSON.generate("pages" => duplicate_pages),
        message: "Gemini returned an unexpected set of filenames."
      )
    end
  end

  describe "#add_transcription! eligibility regression cases" do
    it "rejects a work with no eligible assets before invoking the adapter" do
      allow(service).to receive(:eligible_assets).and_return([])

      expect(service).not_to receive(:request_transcription)

      expect {
        service.add_transcription!
      }.to raise_error(
        described_class::IneligibleWorkError,
        /no usable images were found/
      )

      expect(work.reload.handwriting_transcription_request).to have_attributes(
        status: "failure",
        error: a_string_including("no usable images were found")
      )
    end

    it "rejects a work with too many eligible assets before invoking the adapter" do
      stub_const("#{described_class}::MAX_FILES_TO_TRANSCRIBE", 2)

      expect(service).not_to receive(:request_transcription)

      expect {
        service.add_transcription!
      }.to raise_error(
        described_class::IneligibleWorkError,
        /limiting the number of requested pages to transcribe to 2/
      )

      expect(work.reload.handwriting_transcription_request).to have_attributes(status: "failure")
    end
  end

  describe "#extension_for regression cases" do
    it "rejects an unsupported derivative MIME type" do
      derivative = double(
        "image derivative",
        mime_type: "image/x-unsupported-test"
      )

      expect {
        service.send(:extension_for, derivative)
      }.to raise_error(
        described_class::UnsupportedImageTypeError,
        "Unknown MIME type: image/x-unsupported-test"
      )
    end
  end

  def expect_invalid_response(text, message:)
    images = staged_images
    original_transcripts =
      assets.map { |asset| asset.reload.public_send(asset_attribute_for_transcript) }

    expect(service).not_to receive(:attach_transcripts!)

    expect {
      service.send(
        :process_results,
        response: gemini_response(text: text),
        staged_images: images
      )
    }.to raise_error(
      described_class::InvalidResponseError,
      a_string_including(message)
    )

    expect(assets.map { |asset| asset.reload.public_send(asset_attribute_for_transcript) })
      .to eq(original_transcripts)

    expect(work.reload.handwriting_transcription_request).to have_attributes(
      status: "failure",
      error: a_string_including(message)
    )
  end

  # Builds a stand-in for the HTTP::Response Gemini's generateContent endpoint
  # returns -- either a successful envelope wrapping the given generated `text`,
  # or an error envelope with the given `error_message`.
  # Pass `envelope:` to send a whole response body of your own, instead of one wrapping `text`.
  def gemini_response(text: nil, status_code: 200, error_message: nil, envelope: nil)
    status = instance_double(
      HTTP::Response::Status,
      success?: (200..299).cover?(status_code),
      to_s: status_code.to_s
    )

    body =
      if envelope
        JSON.generate(envelope)
      elsif error_message
        JSON.generate("error" => { "message" => error_message })
      else
        JSON.generate("candidates" => [{ "content" => { "parts" => [{ "text" => text }] } }])
      end

    instance_double(HTTP::Response, status: status, body: body)
  end

  def build_tiff_asset(position:)
    create(
      :asset_with_faked_file,
      :tiff,
      position: position,
      faked_derivatives: {
        download_large: create(
          :stored_uploaded_file,
          file: File.open(
            Rails.root + "spec/test_support/images/30x30.jpg"
          ),
          content_type: "image/jpeg"
        )
      }
    )
  end

  def remove_sha512(asset)
    asset.update_column(:file_data, asset.file_data.deep_merge("metadata" => { "sha512" => nil }))
  end

  def tmpdir
    @tmpdir ||= Dir.mktmpdir
  end

  def pages_for(filenames)
    filenames.zip(sample_transcripts).map do |filename, transcript|
      {
        "filename" => filename,
        "transcript" => transcript
      }
    end
  end
end
