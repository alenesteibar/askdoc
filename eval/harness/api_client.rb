# frozen_string_literal: true

require "net/http"
require "json"
require "uri"
require "securerandom"

# HTTP wrapper for every /api/v1/* call the harness needs.
# Holds the JWT after authenticate() is called.
class ApiClient
  BASE_PATH = "/api/v1"
  MULTIPART_BOUNDARY_PREFIX = "EvalHarness"
  FILE_MIME_TYPES = {
    ".pdf" => "application/pdf",
    ".txt" => "text/plain",
    ".md" => "text/markdown"
  }.freeze

  def initialize(base_url = "http://localhost:3000")
    uri = URI.parse(base_url)
    @host = uri.host
    @port = uri.port
    @token = nil
  end

  def authenticate(email, password)
    data = post_json("/auth/token", { email: email, password: password })
    @token = data.fetch("token")
  end

  def upload_document(title:, file_path:)
    post_multipart("/documents",
      text_fields: { "document[title]" => title },
      file_field: "document[file]",
      file_path: file_path)
  end

  def get_document(id)
    get("/documents/#{id}")
  end

  def create_conversation
    post_json("/conversations", {})
  end

  def send_message(conversation_id:, content:)
    post_json("/conversations/#{conversation_id}/messages", { message: { content: content } })
  end

  def get_messages(conversation_id)
    get("/conversations/#{conversation_id}/messages")
  end

  private

  def get(path)
    http_request(Net::HTTP::Get, path)
  end

  def post_json(path, data)
    http_request(Net::HTTP::Post, path,
      body: data.to_json,
      content_type: "application/json")
  end

  def post_multipart(path, text_fields:, file_field:, file_path:)
    boundary = "#{MULTIPART_BOUNDARY_PREFIX}#{SecureRandom.hex(8)}"
    body = build_multipart_body(text_fields, file_field, file_path, boundary)
    http_request(Net::HTTP::Post, path,
      body: body,
      content_type: "multipart/form-data; boundary=#{boundary}")
  end

  def http_request(klass, path, body: nil, content_type: nil)
    Net::HTTP.start(@host, @port) do |http|
      req = klass.new("#{BASE_PATH}#{path}")
      req["Authorization"] = "Bearer #{@token}" if @token
      if body
        req["Content-Type"] = content_type
        req.body = body
      end
      parse(http.request(req))
    end
  end

  # Builds a raw multipart body. File content is read as binary to handle PDFs.
  def build_multipart_body(text_fields, file_field, file_path, boundary)
    buf = "".b
    text_fields.each do |name, value|
      buf << "--#{boundary}\r\n".b
      buf << "Content-Disposition: form-data; name=\"#{name}\"\r\n\r\n".b
      buf << "#{value}\r\n".b
    end
    filename = File.basename(file_path)
    buf << "--#{boundary}\r\n".b
    buf << "Content-Disposition: form-data; name=\"#{file_field}\"; filename=\"#{filename}\"\r\n".b
    buf << "Content-Type: #{mime_type_for(file_path)}\r\n\r\n".b
    buf << File.binread(file_path)
    buf << "\r\n--#{boundary}--\r\n".b
    buf
  end

  def mime_type_for(file_path)
    FILE_MIME_TYPES.fetch(File.extname(file_path).downcase, "application/octet-stream")
  end

  def parse(response)
    data = begin
      JSON.parse(response.body)
    rescue JSON::ParserError
      { "raw" => response.body }
    end
    raise "API error #{response.code}: #{data}" unless response.is_a?(Net::HTTPSuccess)
    data
  end
end
