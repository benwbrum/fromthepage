# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[7.2].define(version: 2026_12_28_160000) do
  create_table "active_storage_attachments", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ahoy_activity_summaries", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.datetime "date", precision: nil
    t.integer "user_id"
    t.integer "collection_id"
    t.string "activity"
    t.integer "minutes"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["date", "collection_id", "user_id", "activity"], name: "ahoy_activity_day_user_collection", unique: true
  end

  create_table "ahoy_events", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "visit_id"
    t.integer "user_id"
    t.string "name"
    t.text "properties"
    t.datetime "time", precision: nil
    t.index ["name", "time"], name: "index_ahoy_events_on_name_and_time"
    t.index ["user_id", "name"], name: "index_ahoy_events_on_user_id_and_name"
    t.index ["visit_id", "name"], name: "index_ahoy_events_on_visit_id_and_name"
  end

  create_table "ai_transcriptions", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "page_id", null: false
    t.text "source_text", size: :long
    t.text "prompt", size: :long
    t.string "model", null: false
    t.text "reasoning", size: :long
    t.text "metadata", size: :long, collation: "utf8mb4_bin"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "status", default: "new", null: false
    t.text "transcription_json", size: :long
    t.decimal "verbatim_cer", precision: 12, scale: 2
    t.decimal "verbatim_cer_distance", precision: 10
    t.decimal "verbatim_cer_length", precision: 10
    t.decimal "verbatim_wer", precision: 12, scale: 2
    t.decimal "verbatim_wer_distance", precision: 10
    t.decimal "verbatim_wer_length", precision: 10
    t.decimal "text_cer", precision: 12, scale: 2
    t.decimal "text_cer_distance", precision: 10
    t.decimal "text_cer_length", precision: 10
    t.decimal "text_wer", precision: 12, scale: 2
    t.decimal "text_wer_distance", precision: 10
    t.decimal "text_wer_length", precision: 10
    t.decimal "verbatim_non_stopword_accuracy", precision: 12, scale: 2
    t.index ["created_at", "model", "status"], name: "idx_ai_transcriptions_dashboard"
    t.index ["page_id", "id"], name: "index_ai_transcriptions_on_page_id_and_id"
    t.index ["page_id", "model", "created_at"], name: "index_ai_transcriptions_on_page_model_created_at"
    t.index ["page_id", "status", "created_at"], name: "index_ai_transcriptions_on_page_id_and_status_and_created_at"
    t.index ["page_id"], name: "index_ai_transcriptions_on_page_id"
    t.index ["status", "updated_at"], name: "index_ai_transcriptions_on_status_and_updated_at"
    t.index ["status"], name: "index_ai_transcriptions_on_status"
    t.check_constraint "json_valid(`metadata`)", name: "metadata"
  end

  create_table "ai_work_metadata", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "work_id", null: false
    t.text "metadata_json"
    t.text "prompt", size: :medium
    t.string "model", null: false
    t.text "reasoning", size: :medium
    t.text "metadata", size: :long, collation: "utf8mb4_bin"
    t.string "status", default: "new"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "index_ai_work_metadata_on_status"
    t.index ["work_id"], name: "index_ai_work_metadata_on_work_id"
    t.check_constraint "json_valid(`metadata`)", name: "metadata"
    t.text "subject_heading_candidates", size: :medium
    t.bigint "ai_work_metadata_run_id"
    t.datetime "reviewed_at"
    t.text "generation_configuration", size: :medium
    t.index ["ai_work_metadata_run_id"], name: "index_ai_work_metadata_on_ai_work_metadata_run_id"
  end

  create_table "ai_work_metadata_runs", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "collection_id", null: false
    t.integer "user_id"
    t.string "kind", null: false
    t.text "example_work_ids"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "started_at"
    t.text "subject_heading_caches"
    t.bigint "segmentation_run_id"
    t.index ["collection_id"], name: "index_ai_work_metadata_runs_on_collection_id"
    t.index ["segmentation_run_id"], name: "index_ai_work_metadata_runs_on_segmentation_run_id"
    t.index ["user_id"], name: "index_ai_work_metadata_runs_on_user_id"
  end

  create_table "article_article_links", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "source_article_id"
    t.integer "target_article_id"
    t.string "display_text"
    t.datetime "created_on", precision: nil
    t.index ["source_article_id"], name: "index_article_article_links_on_source_article_id"
    t.index ["target_article_id"], name: "index_article_article_links_on_target_article_id"
  end

  create_table "article_versions", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.text "source_text", size: :medium
    t.text "xml_text", size: :medium
    t.integer "user_id"
    t.integer "article_id"
    t.integer "version", default: 0
    t.datetime "created_on", precision: nil
    t.index ["article_id"], name: "index_article_versions_on_article_id"
    t.index ["user_id"], name: "index_article_versions_on_user_id"
  end

  create_table "articles", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.text "source_text", size: :medium
    t.datetime "created_on", precision: nil
    t.integer "lock_version", default: 0
    t.text "xml_text", size: :medium
    t.string "graph_image"
    t.integer "collection_id"
    t.decimal "latitude", precision: 7, scale: 5
    t.decimal "longitude", precision: 8, scale: 5
    t.string "uri"
    t.string "provenance"
    t.integer "created_by_id"
    t.string "birth_date"
    t.string "death_date"
    t.string "sex"
    t.string "race_description"
    t.text "bibliography"
    t.string "short_summary"
    t.string "begun"
    t.string "ended"
    t.index ["collection_id"], name: "index_articles_on_collection_id"
    t.index ["created_by_id"], name: "fk_rails_35e2f292e3"
  end

  create_table "articles_categories", id: false, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "article_id"
    t.integer "category_id"
    t.index ["article_id", "category_id"], name: "index_articles_categories_on_article_id_and_category_id"
  end

  create_table "bulk_exports", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "collection_id"
    t.string "status"
    t.boolean "plaintext_verbatim_page"
    t.boolean "plaintext_verbatim_work"
    t.boolean "plaintext_emended_page"
    t.boolean "plaintext_emended_work"
    t.boolean "plaintext_searchable_page"
    t.boolean "plaintext_searchable_work"
    t.boolean "tei_work"
    t.boolean "html_page"
    t.boolean "html_work"
    t.boolean "subject_csv_collection"
    t.boolean "table_csv_collection"
    t.boolean "table_csv_work"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.boolean "work_metadata_csv", default: false
    t.integer "work_id"
    t.boolean "facing_edition_work"
    t.boolean "text_pdf_work"
    t.boolean "text_docx_work"
    t.boolean "static"
    t.integer "document_set_id"
    t.boolean "subject_details_csv_collection"
    t.boolean "text_only_pdf_work"
    t.string "organization", default: "by_work"
    t.boolean "use_uploaded_filename", default: false
    t.boolean "plaintext_verbatim_zero_index_page", default: false
    t.boolean "owner_mailing_list"
    t.boolean "owner_detailed_activity"
    t.boolean "collection_activity"
    t.boolean "collection_contributors"
    t.string "report_arguments"
    t.boolean "notes_csv"
    t.boolean "admin_searches"
    t.boolean "page_details_csv_work", default: false
    t.boolean "page_details_csv_collection", default: false
    t.boolean "accessible_pdf_work"
    t.string "accessible_pdf_source", default: "human_only"
    t.boolean "accessible_pdf_prepend_ai_warnings", default: false
    t.index ["collection_id"], name: "index_bulk_exports_on_collection_id"
    t.index ["document_set_id"], name: "index_bulk_exports_on_document_set_id"
    t.index ["user_id"], name: "index_bulk_exports_on_user_id"
    t.index ["work_id"], name: "index_bulk_exports_on_work_id"
  end

  create_table "categories", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.integer "parent_id"
    t.integer "collection_id"
    t.datetime "created_on", precision: nil
    t.boolean "gis_enabled", default: false, null: false
    t.boolean "bio_fields_enabled", default: false
    t.boolean "org_fields_enabled"
    t.index ["collection_id"], name: "index_categories_on_collection_id"
    t.index ["parent_id"], name: "index_categories_on_parent_id"
  end

  create_table "cdm_bulk_imports", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.boolean "ocr_correction", default: false
    t.string "collection_param", null: false
    t.text "cdm_urls"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.boolean "generate_ai_draft", default: false
    t.index ["user_id"], name: "index_cdm_bulk_imports_on_user_id"
  end

  create_table "cdm_export_settings", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "collection_id", null: false
    t.string "transcript_source", default: "human_only", null: false
    t.string "fulltext_field"
    t.boolean "include_ai_provenance", default: false, null: false
    t.string "ai_provenance_field"
    t.boolean "prepend_ai_warning", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["collection_id"], name: "index_cdm_export_settings_on_collection_id", unique: true
  end

  create_table "clientperf_results", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "clientperf_uri_id"
    t.integer "milliseconds"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["clientperf_uri_id"], name: "index_clientperf_results_on_clientperf_uri_id"
  end

  create_table "clientperf_uris", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "uri"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["uri"], name: "index_clientperf_uris_on_uri"
  end

  create_table "collection_blocks", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "collection_id", null: false
    t.integer "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["collection_id", "user_id"], name: "index_collection_blocks_on_collection_id_and_user_id", unique: true
    t.index ["user_id"], name: "fk_rails_c117458532"
  end

  create_table "collection_collaborators", id: false, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "collection_id"
  end

  create_table "collection_owners", id: false, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "collection_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
  end

  create_table "collection_reviewers", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "collection_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["collection_id"], name: "index_collection_reviewers_on_collection_id"
    t.index ["user_id"], name: "index_collection_reviewers_on_user_id"
  end

  create_table "collections", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.integer "owner_user_id"
    t.datetime "created_on", precision: nil
    t.text "intro_block", size: :medium
    t.text "footer_block", size: :medium
    t.string "picture"
    t.boolean "supports_document_sets", default: false
    t.boolean "subjects_disabled", default: true
    t.text "transcription_conventions"
    t.string "slug"
    t.boolean "hide_completed", default: true
    t.text "help"
    t.text "link_help"
    t.boolean "field_based", default: false
    t.boolean "voice_recognition", default: false
    t.string "language"
    t.string "text_language"
    t.string "license_key"
    t.integer "pct_completed"
    t.string "default_orientation"
    t.boolean "is_active", default: true
    t.integer "works_count", default: 0
    t.integer "next_untranscribed_page_id"
    t.boolean "api_access", default: false
    t.boolean "facets_enabled", default: false
    t.boolean "user_download", default: false
    t.string "review_type", default: "optional"
    t.string "data_entry_type", default: "text"
    t.text "description_instructions"
    t.boolean "enable_spellcheck", default: false
    t.string "messageboard_slug"
    t.bigint "thredded_messageboard_group_id"
    t.boolean "messageboards_enabled"
    t.datetime "most_recent_deed_created_at", precision: nil
    t.boolean "alphabetize_works", default: true
    t.datetime "featured_at", precision: nil
    t.text "legend"
    t.string "default_overview_orientation"
    t.boolean "hide_notes", default: false
    t.boolean "ai_draft_disabled", default: false
    t.string "visibility", default: "public"
    t.boolean "allow_transcriber_segmentation", default: false, null: false
    t.text "segmentation_title_instructions"
    t.index ["owner_user_id"], name: "index_collections_on_owner_user_id"
    t.index ["slug"], name: "index_collections_on_slug", unique: true
    t.index ["thredded_messageboard_group_id"], name: "index_collections_on_thredded_messageboard_group_id"
    t.index ["visibility"], name: "index_collections_on_visibility"
  end

  create_table "collections_tags", id: false, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "collection_id"
    t.integer "tag_id"
  end

  create_table "comments", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "parent_id"
    t.integer "user_id"
    t.datetime "created_at", precision: nil, null: false
    t.integer "commentable_id", default: 0, null: false
    t.string "commentable_type", default: "", null: false
    t.integer "depth"
    t.string "title"
    t.text "body", size: :medium
    t.string "comment_type", limit: 10, default: "annotation"
    t.string "comment_status", limit: 10
  end

  create_table "deeds", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "deed_type", limit: 10
    t.integer "page_id"
    t.integer "work_id"
    t.integer "collection_id"
    t.integer "article_id"
    t.integer "user_id"
    t.integer "note_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "visit_id"
    t.string "prerender", limit: 8191
    t.string "prerender_mailer", limit: 8191
    t.boolean "is_public", default: true
    t.index ["article_id"], name: "index_deeds_on_article_id"
    t.index ["collection_id", "created_at"], name: "index_deeds_on_collection_id_and_created_at", order: { created_at: :desc }
    t.index ["collection_id", "deed_type", "created_at"], name: "index_deeds_on_collection_id_and_deed_type_and_created_at", order: { created_at: :desc }
    t.index ["collection_id", "user_id", "created_at", "deed_type"], name: "idx_deeds_on_collection_user_created_type"
    t.index ["created_at", "collection_id"], name: "index_deeds_on_created_at_and_collection_id", order: { created_at: :desc }
    t.index ["created_at", "deed_type", "user_id", "collection_id"], name: "idx_deeds_on_created_type_user_collection"
    t.index ["note_id"], name: "index_deeds_on_note_id"
    t.index ["page_id"], name: "index_deeds_on_page_id"
    t.index ["updated_at", "work_id"], name: "index_deeds_on_updated_at_and_work_id"
    t.index ["user_id", "created_at"], name: "index_deeds_on_user_id_and_created_at", order: { created_at: :desc }
    t.index ["visit_id"], name: "index_deeds_on_visit_id"
    t.index ["work_id", "created_at"], name: "index_deeds_on_work_id_and_created_at", order: { created_at: :desc }
    t.index ["work_id", "deed_type", "user_id", "created_at"], name: "index_deeds_on_work_id_and_deed_type_and_user_id_and_created_at", order: { created_at: :desc }
  end

  create_table "document_set_collaborators", id: false, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "document_set_id"
  end

  create_table "document_sets", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "owner_user_id"
    t.integer "collection_id"
    t.string "title"
    t.text "description"
    t.string "picture"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "slug"
    t.integer "pct_completed"
    t.string "default_orientation"
    t.integer "works_count", default: 0
    t.integer "next_untranscribed_page_id"
    t.integer "visibility", default: 0, null: false
    t.datetime "featured_at", precision: nil
    t.index ["collection_id"], name: "index_document_sets_on_collection_id"
    t.index ["owner_user_id"], name: "index_document_sets_on_owner_user_id"
    t.index ["slug"], name: "index_document_sets_on_slug", unique: true
  end

  create_table "document_sets_works", id: false, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "document_set_id", null: false
    t.integer "work_id", null: false
    t.index ["work_id", "document_set_id"], name: "index_document_sets_works_on_work_id_and_document_set_id", unique: true
  end

  create_table "document_uploads", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "collection_id"
    t.string "file"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "status", default: "new"
    t.boolean "preserve_titles", default: false
    t.boolean "ocr", default: false
    t.boolean "generate_ai_draft", default: false
    t.integer "document_set_id"
    t.bigint "upload_file_size"
    t.index ["collection_id"], name: "index_document_uploads_on_collection_id"
    t.index ["document_set_id"], name: "index_document_uploads_on_document_set_id"
    t.index ["user_id"], name: "index_document_uploads_on_user_id"
  end

  create_table "editor_buttons", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "key"
    t.integer "collection_id", null: false
    t.boolean "prefer_html"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["collection_id"], name: "index_editor_buttons_on_collection_id"
  end

  create_table "external_api_requests", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "collection_id", null: false
    t.integer "work_id"
    t.integer "page_id"
    t.string "engine"
    t.string "status"
    t.text "params"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["collection_id"], name: "index_external_api_requests_on_collection_id"
    t.index ["page_id"], name: "index_external_api_requests_on_page_id"
    t.index ["user_id"], name: "index_external_api_requests_on_user_id"
    t.index ["work_id"], name: "index_external_api_requests_on_work_id"
  end

  create_table "facet_configs", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "label"
    t.string "input_type"
    t.integer "order"
    t.integer "metadata_coverage_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["metadata_coverage_id"], name: "index_facet_configs_on_metadata_coverage_id"
  end

  create_table "flags", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "author_user_id"
    t.integer "page_version_id"
    t.integer "article_version_id"
    t.integer "note_id"
    t.string "provenance"
    t.string "status", default: "unconfirmed"
    t.text "snippet"
    t.text "comment"
    t.integer "reporter_user_id"
    t.integer "auditor_user_id"
    t.datetime "content_at", precision: nil
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["article_version_id"], name: "index_flags_on_article_version_id"
    t.index ["auditor_user_id"], name: "index_flags_on_auditor_user_id"
    t.index ["author_user_id"], name: "index_flags_on_author_user_id"
    t.index ["note_id"], name: "index_flags_on_note_id"
    t.index ["page_version_id"], name: "index_flags_on_page_version_id"
    t.index ["reporter_user_id"], name: "index_flags_on_reporter_user_id"
  end

  create_table "friendly_id_slugs", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "slug", null: false
    t.integer "sluggable_id", null: false
    t.string "sluggable_type", limit: 50
    t.string "scope"
    t.datetime "created_at", precision: nil
    t.index ["slug", "sluggable_type", "scope"], name: "index_friendly_id_slugs_on_slug_and_sluggable_type_and_scope", unique: true
    t.index ["slug", "sluggable_type"], name: "index_friendly_id_slugs_on_slug_and_sluggable_type"
    t.index ["sluggable_id"], name: "index_friendly_id_slugs_on_sluggable_id"
    t.index ["sluggable_type"], name: "index_friendly_id_slugs_on_sluggable_type"
  end

  create_table "ia_leaves", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "ia_work_id"
    t.integer "page_id"
    t.integer "page_w"
    t.integer "page_h"
    t.integer "leaf_number"
    t.string "page_number"
    t.string "page_type"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.text "ocr_text"
    t.index ["page_id"], name: "index_ia_leaves_on_page_id"
  end

  create_table "ia_works", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "detail_url"
    t.integer "user_id"
    t.integer "work_id"
    t.string "server"
    t.string "ia_path"
    t.string "book_id"
    t.string "title", limit: 1028
    t.string "creator"
    t.string "collection"
    t.text "description", size: :medium
    t.string "subject"
    t.string "notes"
    t.string "contributor"
    t.string "sponsor"
    t.string "image_count"
    t.integer "title_leaf"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "image_format", default: "jp2"
    t.string "archive_format", default: "zip"
    t.string "scandata_file"
    t.string "djvu_file"
    t.string "zip_file"
    t.boolean "use_ocr", default: false
  end

  create_table "metadata_coverages", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "key"
    t.integer "count", default: 0
    t.integer "collection_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "metadata_description_versions", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.text "metadata_description"
    t.integer "user_id", null: false
    t.integer "work_id", null: false
    t.integer "version_number"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["user_id"], name: "index_metadata_description_versions_on_user_id"
    t.index ["work_id"], name: "index_metadata_description_versions_on_work_id"
  end

  create_table "notes", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.text "body", size: :medium, collation: "utf8mb4_unicode_ci"
    t.integer "user_id"
    t.integer "collection_id"
    t.integer "work_id"
    t.integer "page_id"
    t.integer "parent_id"
    t.integer "depth"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["collection_id"], name: "fk_rails_7d330fa613"
    t.index ["page_id"], name: "index_notes_on_page_id"
    t.index ["work_id"], name: "fk_rails_9fa473ac93"
  end

  create_table "notifications", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.boolean "add_as_owner", default: true
    t.boolean "add_as_collaborator", default: true
    t.boolean "note_added", default: true
    t.boolean "owner_stats", default: false
    t.boolean "user_activity", default: true
    t.integer "user_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.boolean "add_as_reviewer", default: true
  end

  create_table "oai_repositories", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "url"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
  end

  create_table "oai_sets", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "set_spec"
    t.string "repository_url"
    t.integer "user_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
  end

  create_table "omeka_collections", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "omeka_id"
    t.integer "collection_id"
    t.string "title"
    t.string "description"
    t.integer "omeka_site_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
  end

  create_table "omeka_files", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "omeka_id"
    t.integer "omeka_item_id"
    t.string "mime_type"
    t.string "fullsize_url"
    t.string "thumbnail_url"
    t.string "original_filename"
    t.integer "omeka_order"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "page_id"
    t.index ["omeka_id"], name: "index_omeka_files_on_omeka_id"
  end

  create_table "omeka_items", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.string "subject"
    t.string "description"
    t.string "rights"
    t.string "creator"
    t.string "format"
    t.string "coverage"
    t.integer "omeka_site_id"
    t.integer "omeka_id"
    t.string "omeka_url"
    t.integer "omeka_collection_id"
    t.integer "user_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "work_id"
  end

  create_table "omeka_sites", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.string "api_url"
    t.string "api_key"
    t.integer "user_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
  end

  create_table "page_article_links", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "page_id"
    t.integer "article_id"
    t.string "display_text"
    t.datetime "created_on", precision: nil
    t.string "text_type", default: "transcription"
    t.integer "work_id"
    t.index ["article_id", "page_id"], name: "index_page_article_links_on_article_id_and_page_id"
    t.index ["article_id", "work_id"], name: "index_page_article_links_on_article_id_and_work_id"
    t.index ["article_id"], name: "index_page_article_links_on_article_id"
    t.index ["page_id"], name: "index_page_article_links_on_page_id"
    t.index ["work_id", "article_id"], name: "index_page_article_links_on_work_id_and_article_id"
    t.index ["work_id"], name: "index_page_article_links_on_work_id"
  end

  create_table "page_blocks", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "controller"
    t.string "view"
    t.string "tag"
    t.string "description"
    t.text "html", size: :medium
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["controller", "view"], name: "index_page_blocks_on_controller_and_view"
  end

  create_table "page_origins", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "page_id", null: false
    t.bigint "segmentation_run_id", null: false
    t.integer "original_position", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["page_id"], name: "index_page_origins_on_page_id", unique: true
    t.index ["segmentation_run_id"], name: "index_page_origins_on_segmentation_run_id"
  end

  create_table "page_versions", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.text "transcription", size: :medium, collation: "utf8mb4_unicode_ci"
    t.text "xml_transcription", size: :medium, collation: "utf8mb4_unicode_ci"
    t.integer "user_id"
    t.integer "page_id"
    t.integer "work_version", default: 0
    t.integer "page_version", default: 0
    t.datetime "created_on", precision: nil
    t.text "source_translation", collation: "utf8mb4_unicode_ci"
    t.text "xml_translation", collation: "utf8mb4_unicode_ci"
    t.string "status"
    t.text "transcription_json", size: :long, collation: "utf8mb4_bin"
    t.boolean "ai_draft_used", default: false, null: false
    t.index ["page_id"], name: "index_page_versions_on_page_id"
    t.index ["user_id"], name: "index_page_versions_on_user_id"
    t.check_constraint "json_valid(`transcription_json`)", name: "transcription_json"
  end

  create_table "pages", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.text "source_text", size: :medium, collation: "utf8mb4_unicode_ci"
    t.string "base_image"
    t.integer "base_width"
    t.integer "base_height"
    t.integer "shrink_factor"
    t.integer "work_id"
    t.datetime "created_on", precision: nil
    t.integer "position"
    t.integer "lock_version", default: 0
    t.text "xml_text", size: :medium, collation: "utf8mb4_unicode_ci"
    t.integer "page_version_id"
    t.string "status", default: "new", null: false
    t.text "source_translation", size: :medium, collation: "utf8mb4_unicode_ci"
    t.text "xml_translation", size: :medium, collation: "utf8mb4_unicode_ci"
    t.text "search_text", collation: "utf8mb4_unicode_ci"
    t.string "translation_status", default: "new", null: false
    t.text "metadata"
    t.datetime "edit_started_at", precision: nil
    t.integer "edit_started_by_user_id"
    t.integer "line_count"
    t.float "approval_delta"
    t.integer "last_editor_user_id"
    t.datetime "last_note_updated_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.text "transcription_json", size: :long, collation: "utf8mb4_bin"
    t.boolean "is_first_page_candidate"
    t.index ["edit_started_by_user_id"], name: "index_pages_on_edit_started_by_user_id"
    t.index ["search_text"], name: "pages_search_text_index", type: :fulltext
    t.index ["status", "work_id", "edit_started_at"], name: "index_pages_on_status_and_work_id_and_edit_started_at"
    t.index ["status", "work_id"], name: "index_pages_on_status_and_work_id"
    t.index ["work_id", "position"], name: "index_pages_on_work_id_and_position"
    t.index ["work_id"], name: "index_pages_on_work_id"
    t.check_constraint "json_valid(`transcription_json`)", name: "transcription_json"
  end

  create_table "pages_sections", id: false, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "page_id", null: false
    t.integer "section_id", null: false
    t.index ["page_id", "section_id"], name: "index_pages_sections_on_page_id_and_section_id"
    t.index ["section_id", "page_id"], name: "index_pages_sections_on_section_id_and_page_id"
  end

  create_table "plugin_schema_info", id: false, charset: "utf8mb3", collation: "utf8mb3_general_ci", options: "ENGINE=MyISAM", force: :cascade do |t|
    t.string "plugin_name"
    t.integer "version"
  end

  create_table "privacy_preferences", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.boolean "recorded", default: false, null: false
    t.boolean "analytics", default: false, null: false
    t.boolean "marketing", default: false, null: false
    t.index ["user_id"], name: "index_privacy_preferences_on_user_id", unique: true
  end

  create_table "quality_samplings", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "collection_id", null: false
    t.text "sample_set", size: :medium
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["collection_id"], name: "index_quality_samplings_on_collection_id"
    t.index ["user_id"], name: "index_quality_samplings_on_user_id"
  end

  create_table "sc_canvases", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "sc_id"
    t.integer "sc_manifest_id"
    t.integer "page_id"
    t.string "sc_canvas_id"
    t.string "sc_canvas_label"
    t.string "sc_service_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "height"
    t.integer "width"
    t.string "sc_resource_id"
    t.string "sc_service_context"
    t.text "annotations", size: :medium
    t.index ["page_id"], name: "index_sc_canvases_on_page_id"
    t.index ["sc_manifest_id"], name: "index_sc_canvases_on_sc_manifest_id"
  end

  create_table "sc_collections", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "collection_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "at_id"
    t.integer "parent_id"
    t.string "label"
    t.string "version", default: "2"
    t.index ["collection_id"], name: "index_sc_collections_on_collection_id"
  end

  create_table "sc_manifests", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "work_id"
    t.integer "sc_collection_id"
    t.string "sc_id"
    t.text "label"
    t.text "metadata"
    t.string "first_sequence_id"
    t.string "first_sequence_label"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "at_id"
    t.integer "collection_id"
    t.string "version", default: "2"
    t.index ["sc_collection_id"], name: "index_sc_manifests_on_sc_collection_id"
    t.index ["work_id"], name: "index_sc_manifests_on_work_id"
  end

  create_table "search_attempts", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "query"
    t.integer "hits", default: 0
    t.integer "clicks", default: 0
    t.integer "contributions", default: 0
    t.integer "visit_id"
    t.integer "user_id"
    t.boolean "owner", default: false
    t.string "slug"
    t.integer "collection_id"
    t.integer "work_id"
    t.string "search_type"
    t.bigint "document_set_id"
    t.index ["collection_id"], name: "index_search_attempts_on_collection_id"
    t.index ["document_set_id"], name: "index_search_attempts_on_document_set_id"
    t.index ["slug"], name: "index_search_attempts_on_slug", unique: true
    t.index ["user_id"], name: "index_search_attempts_on_user_id"
    t.index ["visit_id"], name: "index_search_attempts_on_visit_id"
    t.index ["work_id"], name: "index_search_attempts_on_work_id"
  end

  create_table "sections", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title"
    t.integer "depth"
    t.integer "position"
    t.integer "work_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["work_id"], name: "index_sections_on_work_id"
  end

  create_table "segmentation_items", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "segmentation_run_id", null: false
    t.integer "page_id", null: false
    t.string "ai_title", limit: 1028
    t.string "title", limit: 1028
    t.string "break_source", default: "ai", null: false
    t.string "title_source", default: "ai", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "removed", default: false, null: false
    t.integer "work_id"
    t.index ["page_id"], name: "index_segmentation_items_on_page_id"
    t.index ["segmentation_run_id", "page_id"], name: "index_segmentation_items_on_segmentation_run_id_and_page_id", unique: true
    t.index ["work_id"], name: "index_segmentation_items_on_work_id"
  end

  create_table "segmentation_logs", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "page_id"
    t.integer "work_id", null: false
    t.string "model", null: false
    t.string "status", default: "finished", null: false
    t.boolean "is_first_page_candidate"
    t.text "error_message"
    t.text "metadata", size: :long, collation: "utf8mb4_bin"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "segmentation_run_id"
    t.integer "first_position"
    t.integer "last_position"
    t.text "response", size: :medium
    t.index ["page_id"], name: "index_segmentation_logs_on_page_id"
    t.index ["segmentation_run_id"], name: "index_segmentation_logs_on_segmentation_run_id"
    t.index ["work_id"], name: "index_segmentation_logs_on_work_id"
    t.check_constraint "json_valid(`metadata`)", name: "metadata"
  end

  create_table "segmentation_runs", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "work_id"
    t.integer "user_id"
    t.string "status", default: "waiting", null: false
    t.text "title_instructions"
    t.string "model", null: false
    t.string "thinking_level"
    t.text "error_message"
    t.datetime "analyzed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "review_position"
    t.integer "source_work_id"
    t.string "source_title", limit: 1028
    t.string "source_identifier"
    t.string "source_uploaded_filename"
    t.integer "source_page_count"
    t.datetime "works_created_at"
    t.index ["user_id"], name: "index_segmentation_runs_on_user_id"
    t.index ["work_id", "status"], name: "index_segmentation_runs_on_work_id_and_status"
  end

  create_table "sessions", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "session_id", default: "", null: false
    t.text "data", size: :medium
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["session_id"], name: "index_sessions_on_session_id"
    t.index ["updated_at"], name: "index_sessions_on_updated_at"
  end

  create_table "solid_cache_entries", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.binary "key", limit: 1024, null: false
    t.binary "value", size: :long, null: false
    t.datetime "created_at", null: false
    t.bigint "key_hash", null: false
    t.integer "byte_size", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_blocked_executions", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "spreadsheet_columns", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "transcription_field_id", null: false
    t.integer "position"
    t.string "label"
    t.string "input_type"
    t.text "options"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["transcription_field_id"], name: "index_spreadsheet_columns_on_transcription_field_id"
  end

  create_table "suspicious_behaviors", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "page_id"
    t.integer "collection_id"
    t.text "metadata", size: :long, collation: "utf8mb4_bin"
    t.string "behavior_type", null: false
    t.string "status", default: "pending", null: false
    t.datetime "resolved_at"
    t.integer "resolved_by_user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["collection_id"], name: "index_suspicious_behaviors_on_collection_id"
    t.index ["page_id"], name: "index_suspicious_behaviors_on_page_id"
    t.index ["resolved_by_user_id"], name: "index_suspicious_behaviors_on_resolved_by_user_id"
    t.index ["user_id"], name: "index_suspicious_behaviors_on_user_id"
    t.check_constraint "json_valid(`metadata`)", name: "metadata"
  end

  create_table "subject_heading_inventories", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "transcription_field_id", null: false
    t.string "filename", null: false
    t.integer "row_count", null: false
    t.text "source_rows", size: :medium, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["transcription_field_id"], name: "index_subject_heading_inventories_on_transcription_field_id", unique: true
  end

  create_table "subject_heading_validations", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "transcription_field_id", null: false
    t.string "filename", null: false
    t.integer "row_count", null: false
    t.text "source_rows", size: :medium, null: false
    t.text "report_csv", size: :medium
    t.string "status", default: "queued", null: false
    t.string "token"
    t.text "error_message"
    t.integer "processed_count", default: 0, null: false
    t.integer "total_count", default: 0, null: false
    t.datetime "completed_at"
    t.datetime "notified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "checkpoint", size: :long
    t.string "worker_attempt"
    t.index ["transcription_field_id"], name: "index_subject_heading_validations_on_transcription_field_id", unique: true
  end

  create_table "subject_headings", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "subject_heading_inventory_id", null: false
    t.string "heading", limit: 1000, null: false
    t.string "uri", limit: 1000
    t.string "normalized_key", limit: 64, null: false
    t.index ["subject_heading_inventory_id", "heading"], name: "index_headings_on_inventory_and_heading", length: { heading: 191 }
    t.index ["subject_heading_inventory_id", "normalized_key"], name: "index_headings_on_inventory_and_key", unique: true
    t.index ["subject_heading_inventory_id"], name: "index_headings_on_inventory"
  end

  create_table "table_cells", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "work_id"
    t.integer "page_id"
    t.integer "section_id"
    t.string "header"
    t.text "content"
    t.integer "row"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "transcription_field_id"
    t.index ["page_id"], name: "index_table_cells_on_page_id"
    t.index ["section_id"], name: "index_table_cells_on_section_id"
    t.index ["transcription_field_id"], name: "index_table_cells_on_transcription_field_id"
    t.index ["work_id"], name: "index_table_cells_on_work_id"
  end

  create_table "tags", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "tag_type"
    t.boolean "canonical"
    t.string "ai_text"
    t.string "message_key"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "tex_figures", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "page_id"
    t.integer "position"
    t.text "source"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["page_id"], name: "index_tex_figures_on_page_id"
  end

  create_table "thredded_categories", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "messageboard_id", null: false
    t.text "name", null: false
    t.text "description"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.text "slug", null: false
    t.index ["messageboard_id", "slug"], name: "index_thredded_categories_on_messageboard_id_and_slug", unique: true, length: { slug: 191 }
    t.index ["messageboard_id"], name: "index_thredded_categories_on_messageboard_id"
    t.index ["name"], name: "thredded_categories_name_ci", length: 191
  end

  create_table "thredded_messageboard_groups", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "name"
    t.integer "position", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "thredded_messageboard_notifications_for_followed_topics", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.bigint "messageboard_id", null: false
    t.string "notifier_key", limit: 90, null: false
    t.boolean "enabled", default: true, null: false
    t.index ["user_id", "messageboard_id", "notifier_key"], name: "thredded_messageboard_notifications_for_followed_topics_unique", unique: true
  end

  create_table "thredded_messageboard_users", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "thredded_user_detail_id", null: false
    t.bigint "thredded_messageboard_id", null: false
    t.datetime "last_seen_at", precision: nil, null: false
    t.index ["thredded_messageboard_id", "last_seen_at"], name: "index_thredded_messageboard_users_for_recently_active"
    t.index ["thredded_messageboard_id", "thredded_user_detail_id"], name: "index_thredded_messageboard_users_primary", unique: true
    t.index ["thredded_user_detail_id"], name: "fk_rails_06e42c62f5"
  end

  create_table "thredded_messageboards", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.text "name", null: false
    t.text "slug"
    t.text "description"
    t.integer "topics_count", default: 0
    t.integer "posts_count", default: 0
    t.integer "position", null: false
    t.bigint "last_topic_id"
    t.bigint "messageboard_group_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.boolean "locked", default: false, null: false
    t.index ["messageboard_group_id"], name: "index_thredded_messageboards_on_messageboard_group_id"
    t.index ["slug"], name: "index_thredded_messageboards_on_slug", unique: true, length: 191
  end

  create_table "thredded_notifications_for_followed_topics", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "notifier_key", limit: 90, null: false
    t.boolean "enabled", default: true, null: false
    t.index ["user_id", "notifier_key"], name: "thredded_notifications_for_followed_topics_unique", unique: true
  end

  create_table "thredded_notifications_for_private_topics", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "notifier_key", limit: 90, null: false
    t.boolean "enabled", default: true, null: false
    t.index ["user_id", "notifier_key"], name: "thredded_notifications_for_private_topics_unique", unique: true
  end

  create_table "thredded_post_moderation_records", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "post_id"
    t.bigint "messageboard_id"
    t.text "post_content"
    t.integer "post_user_id"
    t.text "post_user_name"
    t.integer "moderator_id"
    t.integer "moderation_state", null: false
    t.integer "previous_moderation_state", null: false
    t.timestamp "created_at", default: -> { "current_timestamp() ON UPDATE current_timestamp()" }, null: false
    t.index ["messageboard_id", "created_at"], name: "index_thredded_moderation_records_for_display"
  end

  create_table "thredded_posts", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.text "content"
    t.string "source", limit: 191, default: "web"
    t.bigint "postable_id", null: false
    t.bigint "messageboard_id", null: false
    t.integer "moderation_state", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["content"], name: "thredded_posts_content_fts", type: :fulltext
    t.index ["messageboard_id"], name: "index_thredded_posts_on_messageboard_id"
    t.index ["moderation_state", "updated_at"], name: "index_thredded_posts_for_display"
    t.index ["postable_id", "created_at"], name: "index_thredded_posts_on_postable_id_and_created_at"
    t.index ["postable_id"], name: "index_thredded_posts_on_postable_id"
    t.index ["user_id"], name: "index_thredded_posts_on_user_id"
  end

  create_table "thredded_private_posts", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.text "content"
    t.bigint "postable_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["postable_id", "created_at"], name: "index_thredded_private_posts_on_postable_id_and_created_at"
  end

  create_table "thredded_private_topics", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "last_user_id"
    t.text "title", null: false
    t.text "slug", null: false
    t.integer "posts_count", default: 0
    t.string "hash_id", limit: 20, null: false
    t.datetime "last_post_at", precision: nil
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["hash_id"], name: "index_thredded_private_topics_on_hash_id"
    t.index ["last_post_at"], name: "index_thredded_private_topics_on_last_post_at"
    t.index ["slug"], name: "index_thredded_private_topics_on_slug", unique: true, length: 191
  end

  create_table "thredded_private_users", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "private_topic_id"
    t.integer "user_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["private_topic_id"], name: "index_thredded_private_users_on_private_topic_id"
    t.index ["user_id"], name: "index_thredded_private_users_on_user_id"
  end

  create_table "thredded_topic_categories", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "topic_id", null: false
    t.bigint "category_id", null: false
    t.index ["category_id"], name: "index_thredded_topic_categories_on_category_id"
    t.index ["topic_id"], name: "index_thredded_topic_categories_on_topic_id"
  end

  create_table "thredded_topics", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "last_user_id"
    t.text "title", null: false
    t.text "slug", null: false
    t.bigint "messageboard_id", null: false
    t.integer "posts_count", default: 0, null: false
    t.boolean "sticky", default: false, null: false
    t.boolean "locked", default: false, null: false
    t.string "hash_id", limit: 20, null: false
    t.integer "moderation_state", null: false
    t.datetime "last_post_at", precision: nil
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["hash_id"], name: "index_thredded_topics_on_hash_id"
    t.index ["last_post_at"], name: "index_thredded_topics_on_last_post_at"
    t.index ["messageboard_id"], name: "index_thredded_topics_on_messageboard_id"
    t.index ["moderation_state", "sticky", "updated_at"], name: "index_thredded_topics_for_display"
    t.index ["slug"], name: "index_thredded_topics_on_slug", unique: true, length: 191
    t.index ["title"], name: "thredded_topics_title_fts", type: :fulltext
    t.index ["user_id"], name: "index_thredded_topics_on_user_id"
  end

  create_table "thredded_user_details", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.datetime "latest_activity_at", precision: nil
    t.integer "posts_count", default: 0
    t.integer "topics_count", default: 0
    t.datetime "last_seen_at", precision: nil
    t.integer "moderation_state", default: 0, null: false
    t.timestamp "moderation_state_changed_at"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["latest_activity_at"], name: "index_thredded_user_details_on_latest_activity_at"
    t.index ["moderation_state", "moderation_state_changed_at"], name: "index_thredded_user_details_for_moderations"
    t.index ["user_id"], name: "index_thredded_user_details_on_user_id", unique: true
  end

  create_table "thredded_user_messageboard_preferences", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.bigint "messageboard_id", null: false
    t.boolean "follow_topics_on_mention", default: true, null: false
    t.boolean "auto_follow_topics", default: false, null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["user_id", "messageboard_id"], name: "thredded_user_messageboard_preferences_user_id_messageboard_id", unique: true
  end

  create_table "thredded_user_post_notifications", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.bigint "post_id", null: false
    t.datetime "notified_at", precision: nil, null: false
    t.index ["post_id"], name: "index_thredded_user_post_notifications_on_post_id"
    t.index ["user_id", "post_id"], name: "index_thredded_user_post_notifications_on_user_id_and_post_id", unique: true
  end

  create_table "thredded_user_preferences", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.boolean "follow_topics_on_mention", default: true, null: false
    t.boolean "auto_follow_topics", default: false, null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["user_id"], name: "index_thredded_user_preferences_on_user_id", unique: true
  end

  create_table "thredded_user_private_topic_read_states", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.bigint "postable_id", null: false
    t.integer "unread_posts_count", default: 0, null: false
    t.integer "read_posts_count", default: 0, null: false
    t.integer "integer", default: 0, null: false
    t.timestamp "read_at", default: -> { "current_timestamp() ON UPDATE current_timestamp()" }, null: false
    t.index ["user_id", "postable_id"], name: "thredded_user_private_topic_read_states_user_postable", unique: true
  end

  create_table "thredded_user_topic_follows", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id", null: false
    t.bigint "topic_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.integer "reason", limit: 1
    t.index ["user_id", "topic_id"], name: "thredded_user_topic_follows_user_topic", unique: true
  end

  create_table "thredded_user_topic_read_states", charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.bigint "messageboard_id", null: false
    t.integer "user_id", null: false
    t.bigint "postable_id", null: false
    t.integer "unread_posts_count", default: 0, null: false
    t.integer "read_posts_count", default: 0, null: false
    t.integer "integer", default: 0, null: false
    t.timestamp "read_at", default: -> { "current_timestamp() ON UPDATE current_timestamp()" }, null: false
    t.index ["messageboard_id"], name: "index_thredded_user_topic_read_states_on_messageboard_id"
    t.index ["user_id", "messageboard_id"], name: "thredded_user_topic_read_states_user_messageboard"
    t.index ["user_id", "postable_id"], name: "thredded_user_topic_read_states_user_postable", unique: true
  end

  create_table "transcribe_authorizations", id: false, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "work_id"
  end

  create_table "transcription_fields", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "label"
    t.integer "collection_id"
    t.string "input_type"
    t.text "options"
    t.integer "line_number"
    t.integer "position"
    t.integer "percentage"
    t.integer "page_number"
    t.integer "starting_rows"
    t.float "top_offset", default: 0.0
    t.float "bottom_offset", default: 1.0
    t.boolean "row_highlight", default: false
    t.string "field_type", default: "transcription"
    t.text "subject_heading_instructions"
  end

  create_table "users", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "login"
    t.string "display_name"
    t.string "real_name"
    t.string "email"
    t.boolean "owner", default: false
    t.boolean "admin", default: false
    t.string "encrypted_password", default: "", null: false
    t.string "password_salt", default: "", null: false
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "remember_token"
    t.datetime "remember_token_expires_at", precision: nil
    t.string "location"
    t.string "website"
    t.text "about"
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at", precision: nil
    t.datetime "remember_created_at", precision: nil
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at", precision: nil
    t.datetime "last_sign_in_at", precision: nil
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.string "account_type"
    t.datetime "paid_date", precision: nil
    t.boolean "guest"
    t.string "slug"
    t.boolean "deleted", default: false
    t.string "provider"
    t.string "uid"
    t.datetime "start_date", precision: nil
    t.string "orcid"
    t.string "dictation_language", default: "en-US"
    t.boolean "activity_email"
    t.string "external_id"
    t.string "sso_issuer"
    t.string "preferred_locale"
    t.string "api_key"
    t.string "picture"
    t.text "help"
    t.text "footer_block", size: :medium
    t.boolean "document_sets_on_owner_page", default: false
    t.boolean "segmentation_enabled", default: false
    t.integer "failed_attempts", default: 0, null: false
    t.string "unlock_token"
    t.datetime "locked_at"
    t.index ["deleted"], name: "index_users_on_deleted"
    t.index ["login"], name: "index_users_on_login"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["slug"], name: "index_users_on_slug", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
  end

  create_table "visits", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "visit_token"
    t.string "visitor_token"
    t.string "ip"
    t.text "user_agent"
    t.text "referrer"
    t.text "landing_page"
    t.integer "user_id"
    t.string "referring_domain"
    t.string "search_keyword"
    t.string "browser"
    t.string "os"
    t.string "device_type"
    t.integer "screen_height"
    t.integer "screen_width"
    t.string "country"
    t.string "region"
    t.string "city"
    t.string "postal_code"
    t.decimal "latitude", precision: 10
    t.decimal "longitude", precision: 10
    t.string "utm_source"
    t.string "utm_medium"
    t.string "utm_term"
    t.string "utm_content"
    t.string "utm_campaign"
    t.datetime "started_at", precision: nil
    t.index ["user_id"], name: "index_visits_on_user_id"
    t.index ["visit_token"], name: "index_visits_on_visit_token", unique: true
  end

  create_table "work_facets", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "s0", limit: 512
    t.string "s1", limit: 512
    t.string "s2", limit: 512
    t.string "s3", limit: 512
    t.string "s4", limit: 512
    t.string "s5", limit: 512
    t.string "s6", limit: 512
    t.string "s7", limit: 512
    t.string "s8", limit: 512
    t.string "s9", limit: 512
    t.date "d0"
    t.date "d1"
    t.date "d2"
    t.integer "work_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["work_id"], name: "index_work_facets_on_work_id"
  end

  create_table "work_statistics", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.integer "work_id"
    t.integer "transcribed_pages"
    t.integer "annotated_pages"
    t.integer "total_pages"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "blank_pages", default: 0
    t.integer "incomplete_pages", default: 0
    t.integer "corrected_pages"
    t.integer "needs_review"
    t.integer "translated_pages"
    t.integer "translated_blank"
    t.integer "translated_review"
    t.integer "translated_annotated"
    t.integer "complete"
    t.integer "translation_complete"
    t.integer "line_count"
    t.integer "transcribed_percentage"
    t.integer "needs_review_percentage"
    t.datetime "last_edit_at", precision: nil
    t.index ["work_id", "line_count"], name: "index_work_statistics_on_work_id_and_line_count"
  end

  create_table "works", id: :integer, charset: "utf8mb3", collation: "utf8mb3_general_ci", force: :cascade do |t|
    t.string "title", limit: 1028
    t.text "description", size: :medium
    t.datetime "created_on", precision: nil
    t.integer "owner_user_id"
    t.boolean "restrict_scribes", default: false
    t.integer "transcription_version", default: 0
    t.text "physical_description", size: :medium
    t.text "document_history", size: :medium
    t.text "permission_description", size: :medium
    t.string "location_of_composition"
    t.string "author"
    t.text "transcription_conventions", size: :medium
    t.integer "collection_id"
    t.boolean "scribes_can_edit_titles", default: false
    t.boolean "supports_translation", default: false
    t.text "translation_instructions"
    t.boolean "pages_are_meaningful", default: true
    t.boolean "ocr_correction", default: false
    t.string "slug"
    t.string "picture"
    t.integer "featured_page"
    t.string "identifier"
    t.integer "next_untranscribed_page_id"
    t.text "original_metadata"
    t.string "genre"
    t.string "source_location"
    t.string "source_collection_name"
    t.string "source_box_folder"
    t.boolean "in_scope", default: true
    t.text "editorial_notes"
    t.string "document_date"
    t.string "uploaded_filename"
    t.text "metadata_description"
    t.integer "metadata_description_version_id"
    t.string "description_status", default: "undescribed"
    t.text "searchable_metadata"
    t.string "recipient"
    t.datetime "most_recent_deed_created_at", precision: nil
    t.boolean "edit_metadata_after_split", default: false, null: false
    t.integer "split_from_work_id"
    t.datetime "updated_at", default: -> { "current_timestamp(6)" }, null: false
    t.index ["collection_id", "title"], name: "index_works_on_collection_id_and_title", length: { title: 255 }
    t.index ["collection_id"], name: "index_works_on_collection_id"
    t.index ["metadata_description_version_id"], name: "index_works_on_metadata_description_version_id"
    t.index ["owner_user_id"], name: "index_works_on_owner_user_id"
    t.index ["slug"], name: "index_works_on_slug", unique: true
    t.index ["split_from_work_id"], name: "index_works_on_split_from_work_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ai_transcriptions", "pages", on_delete: :cascade
  add_foreign_key "ai_work_metadata", "ai_work_metadata_runs", on_delete: :nullify
  add_foreign_key "ai_work_metadata", "works", on_delete: :cascade
  add_foreign_key "ai_work_metadata_runs", "collections", on_delete: :cascade
  add_foreign_key "ai_work_metadata_runs", "segmentation_runs", on_delete: :nullify
  add_foreign_key "ai_work_metadata_runs", "users", on_delete: :nullify
  add_foreign_key "bulk_exports", "collections"
  add_foreign_key "bulk_exports", "document_sets"
  add_foreign_key "bulk_exports", "users"
  add_foreign_key "bulk_exports", "works"
  add_foreign_key "cdm_bulk_imports", "users"
  add_foreign_key "cdm_export_settings", "collections"
  add_foreign_key "collection_blocks", "collections"
  add_foreign_key "collection_blocks", "users"
  add_foreign_key "collections", "thredded_messageboard_groups"
  add_foreign_key "editor_buttons", "collections"
  add_foreign_key "external_api_requests", "collections"
  add_foreign_key "external_api_requests", "users"
  add_foreign_key "external_api_requests", "works"
  add_foreign_key "facet_configs", "metadata_coverages"
  add_foreign_key "metadata_description_versions", "users"
  add_foreign_key "metadata_description_versions", "works"
  add_foreign_key "notes", "collections", on_delete: :cascade
  add_foreign_key "notes", "pages", on_delete: :cascade
  add_foreign_key "notes", "works", on_delete: :cascade
  add_foreign_key "page_article_links", "works"
  add_foreign_key "page_origins", "pages", on_delete: :cascade
  add_foreign_key "page_origins", "segmentation_runs", on_delete: :cascade
  add_foreign_key "privacy_preferences", "users", on_delete: :cascade
  add_foreign_key "quality_samplings", "collections"
  add_foreign_key "quality_samplings", "users"
  add_foreign_key "segmentation_items", "pages", on_delete: :cascade
  add_foreign_key "segmentation_items", "segmentation_runs", on_delete: :cascade
  add_foreign_key "segmentation_items", "works", on_delete: :nullify
  add_foreign_key "segmentation_logs", "pages", on_delete: :cascade
  add_foreign_key "segmentation_logs", "segmentation_runs", on_delete: :cascade
  add_foreign_key "segmentation_runs", "users", on_delete: :nullify
  add_foreign_key "segmentation_runs", "works", on_delete: :nullify
  add_foreign_key "spreadsheet_columns", "transcription_fields"
  add_foreign_key "suspicious_behaviors", "collections", on_delete: :nullify
  add_foreign_key "suspicious_behaviors", "pages", on_delete: :nullify
  add_foreign_key "suspicious_behaviors", "users", column: "resolved_by_user_id", on_delete: :nullify
  add_foreign_key "suspicious_behaviors", "users", on_delete: :cascade
  add_foreign_key "thredded_messageboard_users", "thredded_messageboards", on_delete: :cascade
  add_foreign_key "thredded_messageboard_users", "thredded_user_details", on_delete: :cascade
  add_foreign_key "thredded_user_post_notifications", "thredded_posts", column: "post_id", on_delete: :cascade
  add_foreign_key "thredded_user_post_notifications", "users", on_delete: :cascade
  add_foreign_key "work_facets", "works"
  add_foreign_key "works", "metadata_description_versions"
  add_foreign_key "subject_heading_inventories", "transcription_fields", on_delete: :cascade
  add_foreign_key "subject_heading_validations", "transcription_fields", on_delete: :cascade
  add_foreign_key "subject_headings", "subject_heading_inventories", on_delete: :cascade
end
