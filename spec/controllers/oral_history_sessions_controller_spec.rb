require "rails_helper"

describe OralHistorySessionsController, type: :controller, queue_adapter: :inline do
  let(:patron) { create(:patron, :unconfirmed) }

  describe "#create" do
    it "sends a login link" do
      get :create, params: { email: patron.email }

      expect(response).to redirect_to code_oral_history_session_path
      expect(flash[:success]).to eq "We've emailed a sign-in link and code to #{patron.email}."

      email_delivery = ActionMailer::Base.deliveries.first
      expect(email_delivery.to).to eq [patron.email]
    end

    it "normalizes entry to send a login link" do
      get :create, params: { email: " #{patron.email.upcase} " }

      expect(response).to redirect_to code_oral_history_session_path
      expect(flash[:success]).to eq "We've emailed a sign-in link and code to #{patron.email}."

      email_delivery = ActionMailer::Base.deliveries.first
      expect(email_delivery.to).to eq [patron.email]
    end

    it "passes return_to param to code form and email link" do
      get :create, params: { email: patron.email, return_to: "/works/abc" }

      expect(response).to redirect_to(code_oral_history_session_path(return_to: "/works/abc"))
      link = Nokogiri::HTML(ActionMailer::Base.deliveries.first.body.decoded).at_css("a[data-auto-login-link]")["href"]
      expect(Rack::Utils.parse_query(URI(link).query)["return_to"]).to eq "/works/abc"
    end

    describe "for unknown email" do
      it "redirects to email entry form" do
        get :create, params: { email: "no_such_email@example.com" }

        expect(response).to redirect_to(new_oral_history_session_path)
        expect(flash[:auto_link_message]).to eq "Sorry, we have no email on record for no_such_email@example.com. Please check your entry."
      end
    end
  end

  describe "#login" do
    let(:auto_login_link) { patron.generate_token_for(:auto_login) }

    it "authenticates and stores login" do
      get :login, params: { token: auto_login_link}

      expect(controller.current_patron).to eq patron
      expect(response.cookies["remember_patron_token"]).to be_present

      expect(response).to redirect_to(patron_account_path)
    end

    it "confirms an unconfirmed patron" do
      expect(patron).not_to be_confirmed
      get :login, params: { token: auto_login_link}
      expect(patron.reload).to be_confirmed
    end

    it "redirects to local return_to" do
      get :login, params: { token: auto_login_link, return_to: "/works/abc" }
      expect(response).to redirect_to("/works/abc")
    end

    describe "with bad token" do
      it "does not authenticate" do
        get :login, params: { token: "bad token"}

        expect(controller.current_patron).to be nil

        expect(response).to redirect_to(new_oral_history_session_path)
        expect(flash[:auto_link_message]).to eq "Sorry, your link has expired or is not valid. Please enter your email, and we'll send you a new sign-in code."
      end
    end
  end

  describe "#new" do
    render_views

    let(:custom_message) { "this is a custom message" }

    it "includes custom message on login form" do
      get :new, flash: { auto_link_message: custom_message }

      expect(response).to have_http_status(200)
      expect(response.body).to include(custom_message)
    end
  end

  describe "#destroy" do
    it "signs out" do
      sign_in patron
      delete :destroy

      expect(controller.current_patron).to be nil
      expect(response).to have_http_status(:redirect)
      expect(flash[:success]).to include("signed out")
    end
  end
end
