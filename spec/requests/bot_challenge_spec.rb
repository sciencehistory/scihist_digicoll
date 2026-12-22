require "rails_helper"

describe "Bot challenge", type: :request do
  around do |example|
    orig_config = BotChallengePage::BotChallengePageController.bot_challenge_config.dup
    BotChallengePage::BotChallengePageController.bot_challenge_config.enabled = true
    example.run
  ensure
    BotChallengePage::BotChallengePageController.bot_challenge_config = orig_config
  end

  def expect_challenged
    expect(response).to have_http_status(403)
    expect(response.body).to include("bot_challenge_page")
  end

  describe "patron pages" do
    let(:patron) { create(:patron) }

    describe "work show page" do
      let(:availability_mode) { :automatic_request }
      let(:work) { create(:oral_history_work, :available_by_request, published: true, availability_mode: availability_mode) }

      it "challenges patron who can see by-request content" do
        sign_in patron
        get work_path(work.friendlier_id)
        expect_challenged
      end

      it "does not challenge anonymous visitor who is only seeing cover page" do
        get work_path(work.friendlier_id)
        expect(response).to have_http_status(200)
      end

      it "does not challenge patron without access who is only seeing cover page" do
        sign_in create(:patron, :unconfirmed)
        get work_path(work.friendlier_id)
        expect(response).to have_http_status(200)
      end

      describe "direct oral history" do
        let(:availability_mode) { :direct }

        it "does not challenge patron" do
          sign_in patron
          get work_path(work.friendlier_id)
          expect(response).to have_http_status(200)
        end
      end
    end

    describe "request show page" do
      let(:oh_request) { create(:oral_history_request, patron: patron, delivery_status: "approved") }

      before { sign_in patron }

      it "challenges request page" do
        get oral_history_request_path(oh_request)
        expect_challenged
      end
    end
  end

  describe "search and collection pages", solr: true, queue_adapter: :test, indexable_callbacks: true do
    let(:collection) { create(:collection) }

    describe "collection" do
      it "does not challenge first page" do
        get collection_path(collection)
        expect(response).to have_http_status(200)

        get collection_path(collection, page: 1)
        expect(response).to have_http_status(200)
      end

      it "challenges later pages" do
        get collection_path(collection, page: 2)
        expect_challenged
      end

      it "challenges later pages in collection with custom controller" do
        collection = create(:collection, friendlier_id: ScihistDigicoll::Env.lookup(:oral_history_collection_id))
        get collection_path(collection, page: 2)
        expect(controller).to be_instance_of(CollectionShowControllers::OralHistoryCollectionController)
        expect_challenged
      end

      it "challenges facets on first page" do
        get collection_path(collection, f: { subject_facet: ["Chemistry"] })
        expect_challenged
      end
    end

    describe "search" do
      it "does not challenge deep pagination" do
        get search_catalog_path(page: 20)
        expect(response).to have_http_status(200)
      end

      it "challenges facets" do
        get search_catalog_path(f: { subject_facet: ["Chemistry"] })
        expect_challenged
      end
    end
  end
end
