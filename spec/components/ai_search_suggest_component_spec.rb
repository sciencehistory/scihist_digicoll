require 'rails_helper'

describe AiSearchSuggestComponent, type: :component do
  let(:params) { ActionController::Parameters.new }
  let(:search_state) do
    Blacklight::SearchState.new(params, CatalogController.blacklight_config)
  end

  # out of 100 total results, relative to the component's threshold
  let(:threshold_pct) { (described_class::OH_SHARE_THRESHOLD * 100).round }
  let(:oh_count) { threshold_pct - 10 }
  # departments of docs on the current page; models are attached below, as kithe bulk-loads them
  let(:page_departments) { ["Center for Oral History"] }
  let(:solr_response) do
    Blacklight::Solr::Response.new(
      {
        "response" => { "numFound" => 100, "docs" => page_departments.each_index.map { |i| { "id" => "doc#{i}" } } },
        "facet_counts" => { "facet_fields" => { "department_facet" => ["Center for Oral History", oh_count, "Library", 100 - oh_count] } }
      },
      {},
      blacklight_config: CatalogController.blacklight_config
    ).tap do |response|
      response.documents.zip(page_departments) { |doc, dept| doc.model = build(:work, department: dept) }
    end
  end

  describe "with Oral histories genre selected" do
    let(:params) { ActionController::Parameters.new(f: { genre_facet: ["Oral histories"] }) }

    it "renders suggestion linking to oral histories" do
      render_inline(described_class.new(search_state: search_state))

      expected_path = Rails.application.routes.url_helpers.collection_path(ScihistDigicoll::Env.lookup!(:oral_history_collection_id))
      expect(page).to have_css("a[href^='#{expected_path}']", text: "AI-assisted search")
    end
  end

  describe "with other genre selected and oral history results under threshold" do
    let(:params) { ActionController::Parameters.new(f: { genre_facet: ["Photographs"] }) }

    it "renders nothing" do
      render_inline(described_class.new(search_state: search_state, solr_response: solr_response))

      expect(page.text).to be_blank
    end
  end

  describe "with oral history over threshold share of results, solr_response defaulting from controller" do
    let(:oh_count) { threshold_pct + 10 }

    it "renders suggestion" do
      vc_test_controller.instance_variable_set(:@response, solr_response)

      render_inline(described_class.new(search_state: search_state))

      expect(page).to have_css("a", text: "AI-assisted search")
    end
  end

  describe "with oral history over threshold share of results but none on this page" do
    let(:oh_count) { threshold_pct + 10 }
    let(:page_departments) { ["Library"] }

    it "renders nothing" do
      vc_test_controller.instance_variable_set(:@response, solr_response)

      render_inline(described_class.new(search_state: search_state))

      expect(page.text).to be_blank
    end
  end

  it "raises ArgumentError if search_state or solr_response can't be found" do
    expect {
      render_inline(described_class.new(solr_response: solr_response))
    }.to raise_error(ArgumentError, /must pass in search_state/)

    expect {
      render_inline(described_class.new(search_state: search_state))
    }.to raise_error(ArgumentError, /must pass in solr_response/)
  end
end
