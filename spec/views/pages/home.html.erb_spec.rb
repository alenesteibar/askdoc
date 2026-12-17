# frozen_string_literal: true

require "rails_helper"

RSpec.describe "pages/home.html.erb", type: :view do
  subject(:parsed_html) { Nokogiri::HTML.fragment(rendered_html) }

  let(:rendered_html) { render template: "pages/home" }
  let(:sign_up_path) { "/users/new" }
  let(:log_in_path) { "/session/new" }
  let(:repository_url) { "https://github.com/alenesteibar/askdoc" }
  let(:demo_label) { "Try the demo" }

  describe "headline" do
    let(:headline_words) { %w[Drop. Ask. Check.] }

    it "renders one demo-synced word per step" do
      expect(parsed_html.css('h1 [data-landing-demo-target="word"]').map(&:text)).to eq(headline_words)
    end
  end

  describe "calls to action" do
    it "links every sign up call to the sign up page" do
      expect(parsed_html.css("a").select { |link| link.text.casecmp?("sign up") }.map { |link| link["href"] }.uniq).to eq([ sign_up_path ])
    end

    it "links log in to the log in page" do
      expect(parsed_html.at_css("a.login")["href"]).to eq(log_in_path)
    end

    it "keeps both demo buttons disabled until the demo user exists" do
      demo_buttons = parsed_html.css("button").select { |button| button.text.include?(demo_label) }
      expect(demo_buttons.map { |button| button.key?("disabled") }).to eq([ true, true ])
    end
  end

  describe "demo" do
    let(:check_step) { "11" }

    it "ends on the cited passage next to the page" do
      expect(parsed_html.at_css(".demo .callout")["data-in"]).to eq(check_step)
    end
  end

  describe "footer" do
    it "links to the GitHub repository" do
      expect(parsed_html.at_css("a.github")["href"]).to eq(repository_url)
    end
  end
end
