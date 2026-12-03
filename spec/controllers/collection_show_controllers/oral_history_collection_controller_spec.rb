require 'rails_helper'

describe CollectionShowControllers::OralHistoryCollectionController, type: :controller do
  # No Solr or full request needed, we just check splash_page_only? against a request's query string.
  describe "#splash_page_only?" do
    let(:query_string) { "" }

    before do
      controller.request = ActionDispatch::TestRequest.create(Rack::MockRequest.env_for("/?#{query_string}"))
    end

    # test env raises on unpermitted params; production ignores them
    around do |example|
      original = ActionController::Parameters.action_on_unpermitted_parameters
      ActionController::Parameters.action_on_unpermitted_parameters = false
      example.run
    ensure
      ActionController::Parameters.action_on_unpermitted_parameters = original
    end

    describe "empty search" do
      let(:query_string) { "q=" }

      it "shows full results" do
        expect(controller.splash_page_only?).to be false
      end
    end

    describe "only analytics params" do
      let(:query_string) { "_gl=1*1e563fy*_gcl_au*NzM5&_ga=abc&utm_source=site" }

      it "shows splash page" do
        expect(controller.splash_page_only?).to be true
      end
    end
  end
end
