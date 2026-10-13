# frozen_string_literal: true

require "rails_helper"

RSpec.configure do |config|
  config.openapi_root = Rails.root.join("swagger").to_s

  config.openapi_specs = {
    "v1/swagger.yaml" => {
      openapi: "3.0.1",
      info: {
        title: "AskDoc API",
        version: "v1",
        description: <<~DESC
          REST API for AskDoc. Protected endpoints require a JWT bearer token
          obtained from POST /api/v1/auth/token (HS256, expires in 24 hours).
          Send as: Authorization: Bearer <token>.

          Rate limits (60-second window): 60 req/min per IP (general),
          5 req/min per IP (login endpoint), 100 req/min per token.
        DESC
      },
      servers: [
        { url: "https://askdoc.alenesteibar.com", description: "Production" },
        { url: "http://localhost:3000", description: "Local development" }
      ],
      components: {
        securitySchemes: {
          bearerAuth: {
            type: :http,
            scheme: :bearer,
            bearerFormat: "JWT"
          }
        },
        schemas: {
          TokenRequest: {
            type: :object,
            required: %w[email password],
            properties: {
              email: { type: :string, format: :email, example: "user@example.com" },
              password: { type: :string, format: :password, example: "supersecretpassword" }
            }
          },
          TokenResponse: {
            type: :object,
            required: %w[token],
            properties: {
              token: { type: :string, example: "eyJhbGciOiJIUzI1NiJ9..." }
            }
          },
          Document: {
            type: :object,
            required: %w[id title status created_at],
            properties: {
              id: { type: :integer, example: 1 },
              title: { type: :string, example: "Q3 Refund Policy" },
              description: { type: :string, nullable: true, example: "Optional description" },
              status: { type: :string, enum: %w[pending processing processed failed], example: "pending" },
              failure_reason: {
                type: :string,
                nullable: true,
                enum: Document::FAILURE_REASONS.values,
                example: nil,
                description: "Set when status is failed. null otherwise."
              },
              created_at: { type: :string, format: :"date-time", example: "2026-09-25T10:00:00.000Z" },
              file_url: { type: :string, nullable: true, format: :uri, example: nil }
            }
          },
          PaginationMeta: {
            type: :object,
            properties: {
              page: { type: :integer, example: 1 },
              limit: { type: :integer, example: 25 },
              count: { type: :integer, example: 47 },
              pages: { type: :integer, example: 2 },
              from: { type: :integer, example: 1 },
              to: { type: :integer, example: 25 },
              previous: { type: :integer, nullable: true, example: nil },
              next: { type: :integer, nullable: true, example: 2 }
            }
          },
          DocumentListResponse: {
            type: :object,
            required: %w[data meta],
            properties: {
              data: { type: :array, items: { "$ref" => "#/components/schemas/Document" } },
              meta: { "$ref" => "#/components/schemas/PaginationMeta" }
            }
          },
          Conversation: {
            type: :object,
            required: %w[id created_at],
            properties: {
              id: { type: :integer, example: 1 },
              title: { type: :string, nullable: true, example: "What is the refund policy?" },
              created_at: { type: :string, format: :"date-time", example: "2026-09-25T10:00:00.000Z" }
            }
          },
          Citation: {
            type: :object,
            required: %w[id document_id document_title content],
            properties: {
              id: { type: :integer, example: 1 },
              document_id: { type: :integer, example: 1 },
              document_title: { type: :string, example: "Q3 Refund Policy" },
              content: { type: :string, example: "Refunds are processed within 5 business days." }
            }
          },
          Message: {
            type: :object,
            required: %w[id role content citations created_at],
            properties: {
              id: { type: :integer, example: 1 },
              role: { type: :string, enum: %w[user assistant], example: "user" },
              content: { type: :string, example: "What is the refund policy?" },
              status: {
                type: :string,
                nullable: true,
                enum: %w[pending streaming complete failed],
                example: nil,
                description: "Only present on assistant messages. null for user messages."
              },
              failure_reason: {
                type: :string,
                nullable: true,
                enum: Message::FAILURE_REASONS.values,
                example: nil,
                description: "Set when status is failed. null otherwise."
              },
              citations: {
                type: :array,
                items: { "$ref" => "#/components/schemas/Citation" }
              },
              created_at: { type: :string, format: :"date-time", example: "2026-09-25T10:00:00.000Z" }
            }
          },
          MessageRequest: {
            type: :object,
            required: %w[message],
            properties: {
              message: {
                type: :object,
                required: %w[content],
                properties: {
                  content: { type: :string, example: "What is the refund policy?" }
                }
              }
            }
          },
          MessagePairResponse: {
            type: :object,
            required: %w[user_message assistant_message],
            properties: {
              user_message: { "$ref" => "#/components/schemas/Message" },
              assistant_message: { "$ref" => "#/components/schemas/Message" }
            }
          },
          ErrorResponse: {
            type: :object,
            required: %w[error],
            properties: {
              error: {
                type: :object,
                required: %w[code message],
                properties: {
                  code: { type: :string, example: "unauthorized" },
                  message: { type: :string, example: "Unauthorized" }
                }
              }
            }
          },
          ValidationErrorResponse: {
            type: :object,
            required: %w[error],
            properties: {
              error: {
                type: :object,
                required: %w[code message details],
                properties: {
                  code: { type: :string, example: "validation_error" },
                  message: { type: :string, example: "Validation failed" },
                  details: { type: :array, items: { type: :string }, example: [ "Title can't be blank" ] }
                }
              }
            }
          }
        }
      },
      paths: {}
    }
  }

  config.openapi_format = :yaml
end
