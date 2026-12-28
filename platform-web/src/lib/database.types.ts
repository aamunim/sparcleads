export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "public": {
          Tables: {
            "academic_years": {
                  Row: {
                    "admission_closes": string | null,"admission_opens": string | null,"created_at": string,"created_by": string | null,"end_date": string,"id": string,"institution_id": string,"is_current": boolean,"level_id": string | null,"name": string,"start_date": string,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "admission_closes"?: string | null,"admission_opens"?: string | null,"created_at"?: string,"created_by"?: string | null,"end_date": string,"id"?: string,"institution_id": string,"is_current"?: boolean,"level_id"?: string | null,"name": string,"start_date": string,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "admission_closes"?: string | null,"admission_opens"?: string | null,"created_at"?: string,"created_by"?: string | null,"end_date"?: string,"id"?: string,"institution_id"?: string,"is_current"?: boolean,"level_id"?: string | null,"name"?: string,"start_date"?: string,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "academic_years_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "academic_years_level_id_fkey"
      columns: ["level_id"]
isOneToOne: false
      referencedRelation: "institution_levels"
      referencedColumns: ["id"]
    }
                  ]
                },"account_deletion_requests": {
                  Row: {
                    "contact": string,"created_at": string,"decided_at": string | null,"decided_by": string | null,"decision_note": string | null,"id": string,"name": string,"note": string | null,"status": string,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "contact": string,"created_at"?: string,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"id"?: string,"name": string,"note"?: string | null,"status"?: string,"user_id"?: string | null
                  }
                  Update: {
                    "contact"?: string,"created_at"?: string,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"id"?: string,"name"?: string,"note"?: string | null,"status"?: string,"user_id"?: string | null
                  }
                  Relationships: [
                    
                  ]
                },"admission_counters": {
                  Row: {
                    "institution_id": string,"last_value": number,"scope": string
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"last_value"?: number,"scope": string
                  }
                  Update: {
                    "institution_id"?: string,"last_value"?: number,"scope"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "admission_counters_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"admission_credit_answers": {
                  Row: {
                    "confidence": string | null,"decisive": string | null,"done_at": string,"institution_id": string,"lead_id": string,"model": string | null,"provider": string,"shares": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "confidence"?: string | null,"decisive"?: string | null,"done_at"?: string,"institution_id": string,"lead_id": string,"model"?: string | null,"provider": string,"shares"?: NonNullable<Json>
                  }
                  Update: {
                    "confidence"?: string | null,"decisive"?: string | null,"done_at"?: string,"institution_id"?: string,"lead_id"?: string,"model"?: string | null,"provider"?: string,"shares"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "admission_credit_answers_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "admission_credit_answers_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"admission_credits": {
                  Row: {
                    "confidence": string | null,"decisive": string | null,"done_at": string | null,"due_at": string | null,"error": string | null,"institution_id": string,"lead_id": string,"model": string | null,"provider": string | null,"queue_kind": string | null,"requested_by": string | null,"side_note": string | null,"started_at": string | null,"status": string,"tries": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "confidence"?: string | null,"decisive"?: string | null,"done_at"?: string | null,"due_at"?: string | null,"error"?: string | null,"institution_id": string,"lead_id": string,"model"?: string | null,"provider"?: string | null,"queue_kind"?: string | null,"requested_by"?: string | null,"side_note"?: string | null,"started_at"?: string | null,"status"?: string,"tries"?: number,"updated_at"?: string
                  }
                  Update: {
                    "confidence"?: string | null,"decisive"?: string | null,"done_at"?: string | null,"due_at"?: string | null,"error"?: string | null,"institution_id"?: string,"lead_id"?: string,"model"?: string | null,"provider"?: string | null,"queue_kind"?: string | null,"requested_by"?: string | null,"side_note"?: string | null,"started_at"?: string | null,"status"?: string,"tries"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "admission_credits_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "admission_credits_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: true
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"admission_papers": {
                  Row: {
                    "course_ids": (string)[],"created_at": string,"description": string | null,"id": string,"img_height": number | null,"img_max_kb": number | null,"img_width": number | null,"institution_id": string,"is_active": boolean,"is_required": boolean,"name": string,"name_bn": string | null,"pdf_max_kb": number | null,"sort_order": number,"updated_at": string,"upload_accept": string
                  }
                  ComputedFields: never
                  Insert: {
                    "course_ids"?: (string)[],"created_at"?: string,"description"?: string | null,"id"?: string,"img_height"?: number | null,"img_max_kb"?: number | null,"img_width"?: number | null,"institution_id": string,"is_active"?: boolean,"is_required"?: boolean,"name": string,"name_bn"?: string | null,"pdf_max_kb"?: number | null,"sort_order"?: number,"updated_at"?: string,"upload_accept"?: string
                  }
                  Update: {
                    "course_ids"?: (string)[],"created_at"?: string,"description"?: string | null,"id"?: string,"img_height"?: number | null,"img_max_kb"?: number | null,"img_width"?: number | null,"institution_id"?: string,"is_active"?: boolean,"is_required"?: boolean,"name"?: string,"name_bn"?: string | null,"pdf_max_kb"?: number | null,"sort_order"?: number,"updated_at"?: string,"upload_accept"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "admission_papers_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"admission_shares": {
                  Row: {
                    "id": string,"institution_id": string,"lead_id": string,"method": string,"reason": string | null,"set_at": string,"set_by": string | null,"share": number,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"institution_id": string,"lead_id": string,"method"?: string,"reason"?: string | null,"set_at"?: string,"set_by"?: string | null,"share": number,"user_id": string
                  }
                  Update: {
                    "id"?: string,"institution_id"?: string,"lead_id"?: string,"method"?: string,"reason"?: string | null,"set_at"?: string,"set_by"?: string | null,"share"?: number,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "admission_shares_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "admission_shares_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"admission_targets": {
                  Row: {
                    "course_id": string,"institution_id": string,"month": string,"target": number,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "course_id": string,"institution_id": string,"month": string,"target": number,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "course_id"?: string,"institution_id"?: string,"month"?: string,"target"?: number,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "admission_targets_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "admission_targets_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"admission_tests": {
                  Row: {
                    "academic_year_id": string | null,"booking_open": boolean,"capacity": number | null,"card_prefix": string,"centre": string | null,"change_hours": number,"course_id": string,"created_at": string,"created_by": string | null,"held_at": string | null,"id": string,"institution_id": string,"name": string,"public_token": string | null,"remind_sms": boolean,"rooms": NonNullable<Json>,"status": string,"tie_rule": string,"total_marks": number
                  }
                  ComputedFields: never
                  Insert: {
                    "academic_year_id"?: string | null,"booking_open"?: boolean,"capacity"?: number | null,"card_prefix"?: string,"centre"?: string | null,"change_hours"?: number,"course_id": string,"created_at"?: string,"created_by"?: string | null,"held_at"?: string | null,"id"?: string,"institution_id": string,"name": string,"public_token"?: string | null,"remind_sms"?: boolean,"rooms"?: NonNullable<Json>,"status"?: string,"tie_rule"?: string,"total_marks"?: number
                  }
                  Update: {
                    "academic_year_id"?: string | null,"booking_open"?: boolean,"capacity"?: number | null,"card_prefix"?: string,"centre"?: string | null,"change_hours"?: number,"course_id"?: string,"created_at"?: string,"created_by"?: string | null,"held_at"?: string | null,"id"?: string,"institution_id"?: string,"name"?: string,"public_token"?: string | null,"remind_sms"?: boolean,"rooms"?: NonNullable<Json>,"status"?: string,"tie_rule"?: string,"total_marks"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "admission_tests_academic_year_id_fkey"
      columns: ["academic_year_id"]
isOneToOne: false
      referencedRelation: "academic_years"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "admission_tests_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "admission_tests_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"ai_chance_requests": {
                  Row: {
                    "created_at": string,"id": number,"institution_id": string,"leads": number,"many": boolean,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: never,"institution_id": string,"leads"?: number,"many"?: boolean,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: never,"institution_id"?: string,"leads"?: number,"many"?: boolean,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "ai_chance_requests_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"ai_chance_runs": {
                  Row: {
                    "institution_id": string,"last_daily": string | null,"last_daily_at": string | null,"last_daily_queued": number
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"last_daily"?: string | null,"last_daily_at"?: string | null,"last_daily_queued"?: number
                  }
                  Update: {
                    "institution_id"?: string,"last_daily"?: string | null,"last_daily_at"?: string | null,"last_daily_queued"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "ai_chance_runs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: true
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"ai_provider_status": {
                  Row: {
                    "id": string,"institution_id": string,"key_hint": string | null,"key_set_at": string | null,"key_set_by": string | null,"last_error": string | null,"last_ok_at": string | null,"last_problem": string | null,"last_problem_at": string | null,"model_auto": string | null,"models": NonNullable<Json>,"paused_until": string | null,"provider": string,"test_at": string | null,"test_requested_at": string | null,"test_started_at": string | null,"test_state": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"institution_id": string,"key_hint"?: string | null,"key_set_at"?: string | null,"key_set_by"?: string | null,"last_error"?: string | null,"last_ok_at"?: string | null,"last_problem"?: string | null,"last_problem_at"?: string | null,"model_auto"?: string | null,"models"?: NonNullable<Json>,"paused_until"?: string | null,"provider": string,"test_at"?: string | null,"test_requested_at"?: string | null,"test_started_at"?: string | null,"test_state"?: string
                  }
                  Update: {
                    "id"?: string,"institution_id"?: string,"key_hint"?: string | null,"key_set_at"?: string | null,"key_set_by"?: string | null,"last_error"?: string | null,"last_ok_at"?: string | null,"last_problem"?: string | null,"last_problem_at"?: string | null,"model_auto"?: string | null,"models"?: NonNullable<Json>,"paused_until"?: string | null,"provider"?: string,"test_at"?: string | null,"test_requested_at"?: string | null,"test_started_at"?: string | null,"test_state"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "ai_provider_status_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"ai_usage_daily": {
                  Row: {
                    "cache_read": number,"cache_write": number,"cost_usd": number,"day": string,"feature": string,"institution_id": string,"model": string,"provider": string,"runs": number,"tokens_in": number,"tokens_out": number
                  }
                  ComputedFields: never
                  Insert: {
                    "cache_read"?: number,"cache_write"?: number,"cost_usd"?: number,"day": string,"feature": string,"institution_id": string,"model": string,"provider": string,"runs"?: number,"tokens_in"?: number,"tokens_out"?: number
                  }
                  Update: {
                    "cache_read"?: number,"cache_write"?: number,"cost_usd"?: number,"day"?: string,"feature"?: string,"institution_id"?: string,"model"?: string,"provider"?: string,"runs"?: number,"tokens_in"?: number,"tokens_out"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "ai_usage_daily_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"announcement_reads": {
                  Row: {
                    "announcement_id": string,"dismissed_at": string | null,"seen_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "announcement_id": string,"dismissed_at"?: string | null,"seen_at"?: string,"user_id": string
                  }
                  Update: {
                    "announcement_id"?: string,"dismissed_at"?: string | null,"seen_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "announcement_reads_announcement_id_fkey"
      columns: ["announcement_id"]
isOneToOne: false
      referencedRelation: "announcements"
      referencedColumns: ["id"]
    }
                  ]
                },"announcements": {
                  Row: {
                    "audience": NonNullable<Json>,"body_bn": string,"body_en": string,"button_label": string | null,"button_url": string | null,"created_at": string,"created_by": string | null,"ends_at": string | null,"id": string,"push": boolean,"pushed_at": string | null,"severity": string,"starts_at": string,"title_bn": string,"title_en": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "audience"?: NonNullable<Json>,"body_bn"?: string,"body_en"?: string,"button_label"?: string | null,"button_url"?: string | null,"created_at"?: string,"created_by"?: string | null,"ends_at"?: string | null,"id"?: string,"push"?: boolean,"pushed_at"?: string | null,"severity"?: string,"starts_at"?: string,"title_bn": string,"title_en": string,"updated_at"?: string
                  }
                  Update: {
                    "audience"?: NonNullable<Json>,"body_bn"?: string,"body_en"?: string,"button_label"?: string | null,"button_url"?: string | null,"created_at"?: string,"created_by"?: string | null,"ends_at"?: string | null,"id"?: string,"push"?: boolean,"pushed_at"?: string | null,"severity"?: string,"starts_at"?: string,"title_bn"?: string,"title_en"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"api_keys": {
                  Row: {
                    "created_at": string,"created_by": string | null,"id": string,"institution_id": string,"last_used_at": string | null,"name": string,"prefix": string,"revoked_at": string | null,"revoked_by": string | null,"scopes": (string)[],"source_id": string | null,"use_count": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id": string,"last_used_at"?: string | null,"name": string,"prefix": string,"revoked_at"?: string | null,"revoked_by"?: string | null,"scopes"?: (string)[],"source_id"?: string | null,"use_count"?: number
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id"?: string,"last_used_at"?: string | null,"name"?: string,"prefix"?: string,"revoked_at"?: string | null,"revoked_by"?: string | null,"scopes"?: (string)[],"source_id"?: string | null,"use_count"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "api_keys_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "api_keys_source_id_fkey"
      columns: ["source_id"]
isOneToOne: false
      referencedRelation: "lead_sources"
      referencedColumns: ["id"]
    }
                  ]
                },"app_nudges": {
                  Row: {
                    "closed_at": string | null,"created_at": string,"created_by": string | null,"id": string,"institution_id": string,"kind": string,"message": string | null,"reason": string,"seen_at": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "closed_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id": string,"kind"?: string,"message"?: string | null,"reason": string,"seen_at"?: string | null,"user_id": string
                  }
                  Update: {
                    "closed_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"message"?: string | null,"reason"?: string,"seen_at"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "app_nudges_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"app_sessions": {
                  Row: {
                    "active_sec": number,"app_version": string | null,"device_key": string | null,"device_label": string | null,"ended": boolean,"id": string,"institution_id": string,"last_seen_at": string,"started_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active_sec"?: number,"app_version"?: string | null,"device_key"?: string | null,"device_label"?: string | null,"ended"?: boolean,"id": string,"institution_id": string,"last_seen_at": string,"started_at": string,"user_id": string
                  }
                  Update: {
                    "active_sec"?: number,"app_version"?: string | null,"device_key"?: string | null,"device_label"?: string | null,"ended"?: boolean,"id"?: string,"institution_id"?: string,"last_seen_at"?: string,"started_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "app_sessions_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"app_settings": {
                  Row: {
                    "institution_id": string,"key": string,"updated_at": string,"updated_by": string | null,"value": NonNullable<Json>,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"key": string,"updated_at"?: string,"updated_by"?: string | null,"value": NonNullable<Json>,"version"?: number
                  }
                  Update: {
                    "institution_id"?: string,"key"?: string,"updated_at"?: string,"updated_by"?: string | null,"value"?: NonNullable<Json>,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "app_settings_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "app_settings_key_fkey"
      columns: ["key"]
isOneToOne: false
      referencedRelation: "setting_definitions"
      referencedColumns: ["key"]
    }
                  ]
                },"applicant_feedback_requests": {
                  Row: {
                    "channel": string | null,"comment": string | null,"contact_ok": boolean | null,"created_at": string,"deliver_after": string,"email_id": number | null,"expires_at": string | null,"host_user_id": string | null,"id": string,"institution_id": string,"kind": string,"lang": string | null,"lead_id": string,"message_id": number | null,"opened_at": string | null,"rating": number | null,"sent_at": string | null,"skip_reason": string | null,"source_id": string,"status": string,"submitted_at": string | null,"token_hash": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "channel"?: string | null,"comment"?: string | null,"contact_ok"?: boolean | null,"created_at"?: string,"deliver_after": string,"email_id"?: number | null,"expires_at"?: string | null,"host_user_id"?: string | null,"id"?: string,"institution_id": string,"kind": string,"lang"?: string | null,"lead_id": string,"message_id"?: number | null,"opened_at"?: string | null,"rating"?: number | null,"sent_at"?: string | null,"skip_reason"?: string | null,"source_id": string,"status"?: string,"submitted_at"?: string | null,"token_hash"?: string | null
                  }
                  Update: {
                    "channel"?: string | null,"comment"?: string | null,"contact_ok"?: boolean | null,"created_at"?: string,"deliver_after"?: string,"email_id"?: number | null,"expires_at"?: string | null,"host_user_id"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"lang"?: string | null,"lead_id"?: string,"message_id"?: number | null,"opened_at"?: string | null,"rating"?: number | null,"sent_at"?: string | null,"skip_reason"?: string | null,"source_id"?: string,"status"?: string,"submitted_at"?: string | null,"token_hash"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "applicant_feedback_requests_email_id_fkey"
      columns: ["email_id"]
isOneToOne: false
      referencedRelation: "email_messages"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "applicant_feedback_requests_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "applicant_feedback_requests_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "applicant_feedback_requests_message_id_fkey"
      columns: ["message_id"]
isOneToOne: false
      referencedRelation: "sms_messages"
      referencedColumns: ["id"]
    }
                  ]
                },"approval_decisions": {
                  Row: {
                    "approver_id": string | null,"comment": string | null,"decided_at": string,"decision": string,"id": string,"institution_id": string,"request_id": string,"step": number
                  }
                  ComputedFields: never
                  Insert: {
                    "approver_id"?: string | null,"comment"?: string | null,"decided_at"?: string,"decision": string,"id"?: string,"institution_id": string,"request_id": string,"step": number
                  }
                  Update: {
                    "approver_id"?: string | null,"comment"?: string | null,"decided_at"?: string,"decision"?: string,"id"?: string,"institution_id"?: string,"request_id"?: string,"step"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "approval_decisions_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "approval_decisions_request_id_fkey"
      columns: ["request_id"]
isOneToOne: false
      referencedRelation: "approval_requests"
      referencedColumns: ["id"]
    }
                  ]
                },"approval_flows": {
                  Row: {
                    "active": boolean,"conditions": NonNullable<Json>,"id": string,"institution_id": string,"steps": NonNullable<Json>,"subject_kind": string,"timeout_hours": number,"updated_at": string,"updated_by": string | null,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"conditions"?: NonNullable<Json>,"id"?: string,"institution_id": string,"steps": NonNullable<Json>,"subject_kind": string,"timeout_hours"?: number,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
                  }
                  Update: {
                    "active"?: boolean,"conditions"?: NonNullable<Json>,"id"?: string,"institution_id"?: string,"steps"?: NonNullable<Json>,"subject_kind"?: string,"timeout_hours"?: number,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "approval_flows_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"approval_requests": {
                  Row: {
                    "amount": number | null,"current_step": number,"decided_at": string | null,"decided_by": string | null,"escalated": boolean,"flow_id": string | null,"flow_version": number,"id": string,"institution_id": string,"lead_id": string | null,"payload": NonNullable<Json>,"percent": number | null,"requested_at": string,"requested_by": string | null,"status": string,"step_started_at": string,"steps": NonNullable<Json>,"subject_id": string | null,"subject_kind": string,"summary": string,"timeout_hours": number
                  }
                  ComputedFields: never
                  Insert: {
                    "amount"?: number | null,"current_step"?: number,"decided_at"?: string | null,"decided_by"?: string | null,"escalated"?: boolean,"flow_id"?: string | null,"flow_version": number,"id"?: string,"institution_id": string,"lead_id"?: string | null,"payload"?: NonNullable<Json>,"percent"?: number | null,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"step_started_at"?: string,"steps": NonNullable<Json>,"subject_id"?: string | null,"subject_kind": string,"summary": string,"timeout_hours": number
                  }
                  Update: {
                    "amount"?: number | null,"current_step"?: number,"decided_at"?: string | null,"decided_by"?: string | null,"escalated"?: boolean,"flow_id"?: string | null,"flow_version"?: number,"id"?: string,"institution_id"?: string,"lead_id"?: string | null,"payload"?: NonNullable<Json>,"percent"?: number | null,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"step_started_at"?: string,"steps"?: NonNullable<Json>,"subject_id"?: string | null,"subject_kind"?: string,"summary"?: string,"timeout_hours"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "approval_requests_flow_id_fkey"
      columns: ["flow_id"]
isOneToOne: false
      referencedRelation: "approval_flows"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "approval_requests_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "approval_requests_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"audit_log": {
                  Row: {
                    "action": string,"actor_id": string | null,"after": Json | null,"at": string,"before": Json | null,"by_platform": boolean,"id": number,"institution_id": string,"object_id": string | null,"object_kind": string
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"actor_id"?: string | null,"after"?: Json | null,"at"?: string,"before"?: Json | null,"by_platform"?: boolean,"id"?: never,"institution_id": string,"object_id"?: string | null,"object_kind": string
                  }
                  Update: {
                    "action"?: string,"actor_id"?: string | null,"after"?: Json | null,"at"?: string,"before"?: Json | null,"by_platform"?: boolean,"id"?: never,"institution_id"?: string,"object_id"?: string | null,"object_kind"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "audit_log_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"batch_sections": {
                  Row: {
                    "batch_id": string,"created_at": string,"id": string,"institution_id": string,"is_active": boolean,"name": string,"seat_capacity": number | null,"sort_order": number
                  }
                  ComputedFields: never
                  Insert: {
                    "batch_id": string,"created_at"?: string,"id"?: string,"institution_id": string,"is_active"?: boolean,"name": string,"seat_capacity"?: number | null,"sort_order"?: number
                  }
                  Update: {
                    "batch_id"?: string,"created_at"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"name"?: string,"seat_capacity"?: number | null,"sort_order"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "batch_sections_batch_id_fkey"
      columns: ["batch_id"]
isOneToOne: false
      referencedRelation: "batches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "batch_sections_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"batches": {
                  Row: {
                    "academic_year_id": string | null,"class_time": string | null,"course_id": string,"id": string,"institution_id": string,"is_active": boolean,"name": string,"seat_capacity": number | null,"sort_order": number,"start_date": string | null,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "academic_year_id"?: string | null,"class_time"?: string | null,"course_id": string,"id"?: string,"institution_id": string,"is_active"?: boolean,"name": string,"seat_capacity"?: number | null,"sort_order"?: number,"start_date"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "academic_year_id"?: string | null,"class_time"?: string | null,"course_id"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"name"?: string,"seat_capacity"?: number | null,"sort_order"?: number,"start_date"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "batches_academic_year_id_fkey"
      columns: ["academic_year_id"]
isOneToOne: false
      referencedRelation: "academic_years"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "batches_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "batches_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"billing_gateway_events": {
                  Row: {
                    "created_at": string,"detail": NonNullable<Json>,"gateway": string,"id": number,"kind": string,"ref": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"detail"?: NonNullable<Json>,"gateway": string,"id"?: never,"kind": string,"ref": string
                  }
                  Update: {
                    "created_at"?: string,"detail"?: NonNullable<Json>,"gateway"?: string,"id"?: never,"kind"?: string,"ref"?: string
                  }
                  Relationships: [
                    
                  ]
                },"billing_payments": {
                  Row: {
                    "amount": number,"confirmed_by": string | null,"created_at": string,"duplicate": boolean,"failure_reason": string | null,"gateway": string | null,"gateway_ref": string | null,"gateway_txn": string | null,"id": string,"institution_id": string,"invoice_id": string,"method": string,"settled_at": string | null,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"confirmed_by"?: string | null,"created_at"?: string,"duplicate"?: boolean,"failure_reason"?: string | null,"gateway"?: string | null,"gateway_ref"?: string | null,"gateway_txn"?: string | null,"id"?: string,"institution_id": string,"invoice_id": string,"method": string,"settled_at"?: string | null,"status"?: string
                  }
                  Update: {
                    "amount"?: number,"confirmed_by"?: string | null,"created_at"?: string,"duplicate"?: boolean,"failure_reason"?: string | null,"gateway"?: string | null,"gateway_ref"?: string | null,"gateway_txn"?: string | null,"id"?: string,"institution_id"?: string,"invoice_id"?: string,"method"?: string,"settled_at"?: string | null,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "billing_payments_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "billing_payments_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "invoices"
      referencedColumns: ["id"]
    }
                  ]
                },"blocked_contacts": {
                  Row: {
                    "added_by": string | null,"created_at": string,"expires_at": string | null,"id": string,"institution_id": string,"kind": string,"reason": string | null,"value_norm": string
                  }
                  ComputedFields: never
                  Insert: {
                    "added_by"?: string | null,"created_at"?: string,"expires_at"?: string | null,"id"?: string,"institution_id": string,"kind": string,"reason"?: string | null,"value_norm": string
                  }
                  Update: {
                    "added_by"?: string | null,"created_at"?: string,"expires_at"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"reason"?: string | null,"value_norm"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "blocked_contacts_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"blocked_words": {
                  Row: {
                    "added_by": string | null,"created_at": string,"id": string,"institution_id": string,"match": string,"word": string
                  }
                  ComputedFields: never
                  Insert: {
                    "added_by"?: string | null,"created_at"?: string,"id"?: string,"institution_id": string,"match"?: string,"word": string
                  }
                  Update: {
                    "added_by"?: string | null,"created_at"?: string,"id"?: string,"institution_id"?: string,"match"?: string,"word"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "blocked_words_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"branches": {
                  Row: {
                    "code": string | null,"created_at": string,"id": string,"institution_id": string,"is_active": boolean,"name": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code"?: string | null,"created_at"?: string,"id"?: string,"institution_id": string,"is_active"?: boolean,"name": string,"updated_at"?: string
                  }
                  Update: {
                    "code"?: string | null,"created_at"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"name"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "branches_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"call_locks": {
                  Row: {
                    "channel": string,"expires_at": string,"institution_id": string,"lead_id": string,"source": string,"started_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "channel"?: string,"expires_at": string,"institution_id": string,"lead_id": string,"source"?: string,"started_at"?: string,"user_id": string
                  }
                  Update: {
                    "channel"?: string,"expires_at"?: string,"institution_id"?: string,"lead_id"?: string,"source"?: string,"started_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "call_locks_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "call_locks_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"call_logs": {
                  Row: {
                    "called_at": string,"channel": string,"created_at": string,"delete_reason": string | null,"deleted_at": string | null,"deleted_by": string | null,"device_call_id": string | null,"device_id": string | null,"direction": string,"duration_sec": number | null,"id": string,"institution_id": string,"lead_id": string,"media": string | null,"notes": string | null,"outcome": string,"phone_verified": boolean,"sim_label": string | null,"source": string,"template_id": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "called_at"?: string,"channel"?: string,"created_at"?: string,"delete_reason"?: string | null,"deleted_at"?: string | null,"deleted_by"?: string | null,"device_call_id"?: string | null,"device_id"?: string | null,"direction"?: string,"duration_sec"?: number | null,"id"?: string,"institution_id": string,"lead_id": string,"media"?: string | null,"notes"?: string | null,"outcome": string,"phone_verified"?: boolean,"sim_label"?: string | null,"source"?: string,"template_id"?: string | null,"user_id": string
                  }
                  Update: {
                    "called_at"?: string,"channel"?: string,"created_at"?: string,"delete_reason"?: string | null,"deleted_at"?: string | null,"deleted_by"?: string | null,"device_call_id"?: string | null,"device_id"?: string | null,"direction"?: string,"duration_sec"?: number | null,"id"?: string,"institution_id"?: string,"lead_id"?: string,"media"?: string | null,"notes"?: string | null,"outcome"?: string,"phone_verified"?: boolean,"sim_label"?: string | null,"source"?: string,"template_id"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "call_logs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "call_logs_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "call_logs_template_fk"
      columns: ["template_id"]
isOneToOne: false
      referencedRelation: "message_templates"
      referencedColumns: ["id"]
    }
                  ]
                },"call_sync_devices": {
                  Row: {
                    "app_version": string | null,"device_id": string,"device_label": string | null,"directory_size": number | null,"enabled": boolean,"institution_id": string,"last_error": string | null,"last_sync_at": string | null,"permission": string | null,"sim_label": string | null,"updated_at": string,"user_id": string,"waiting": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "app_version"?: string | null,"device_id": string,"device_label"?: string | null,"directory_size"?: number | null,"enabled"?: boolean,"institution_id": string,"last_error"?: string | null,"last_sync_at"?: string | null,"permission"?: string | null,"sim_label"?: string | null,"updated_at"?: string,"user_id": string,"waiting"?: number | null
                  }
                  Update: {
                    "app_version"?: string | null,"device_id"?: string,"device_label"?: string | null,"directory_size"?: number | null,"enabled"?: boolean,"institution_id"?: string,"last_error"?: string | null,"last_sync_at"?: string | null,"permission"?: string | null,"sim_label"?: string | null,"updated_at"?: string,"user_id"?: string,"waiting"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "call_sync_devices_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"campaigns": {
                  Row: {
                    "cost": number | null,"end_date": string | null,"id": string,"institution_id": string,"is_active": boolean,"name": string,"sort_order": number,"source_id": string | null,"start_date": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "cost"?: number | null,"end_date"?: string | null,"id"?: string,"institution_id": string,"is_active"?: boolean,"name": string,"sort_order"?: number,"source_id"?: string | null,"start_date"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "cost"?: number | null,"end_date"?: string | null,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"name"?: string,"sort_order"?: number,"source_id"?: string | null,"start_date"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "campaigns_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "campaigns_source_id_fkey"
      columns: ["source_id"]
isOneToOne: false
      referencedRelation: "lead_sources"
      referencedColumns: ["id"]
    }
                  ]
                },"competitors": {
                  Row: {
                    "area": string | null,"created_at": string,"created_by": string | null,"id": string,"institution_id": string,"is_active": boolean,"kind": string,"merged_into": string | null,"name": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "area"?: string | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id": string,"is_active"?: boolean,"kind"?: string,"merged_into"?: string | null,"name": string,"updated_at"?: string
                  }
                  Update: {
                    "area"?: string | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"kind"?: string,"merged_into"?: string | null,"name"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "competitors_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "competitors_merged_into_fkey"
      columns: ["merged_into"]
isOneToOne: false
      referencedRelation: "competitors"
      referencedColumns: ["id"]
    }
                  ]
                },"concession_types": {
                  Row: {
                    "active": boolean,"basis": string,"cap_percent": number | null,"course_ids": (string)[],"eligibility_note": string | null,"fee_name": string | null,"id": string,"institution_id": string,"key": string,"label_bn": string | null,"label_en": string,"max_amount": number | null,"paper_id": string | null,"sort_order": number,"stacking": string,"suggest": string | null,"updated_at": string,"valid_from": string | null,"valid_to": string | null,"value": number
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"basis": string,"cap_percent"?: number | null,"course_ids"?: (string)[],"eligibility_note"?: string | null,"fee_name"?: string | null,"id"?: string,"institution_id": string,"key": string,"label_bn"?: string | null,"label_en": string,"max_amount"?: number | null,"paper_id"?: string | null,"sort_order"?: number,"stacking"?: string,"suggest"?: string | null,"updated_at"?: string,"valid_from"?: string | null,"valid_to"?: string | null,"value": number
                  }
                  Update: {
                    "active"?: boolean,"basis"?: string,"cap_percent"?: number | null,"course_ids"?: (string)[],"eligibility_note"?: string | null,"fee_name"?: string | null,"id"?: string,"institution_id"?: string,"key"?: string,"label_bn"?: string | null,"label_en"?: string,"max_amount"?: number | null,"paper_id"?: string | null,"sort_order"?: number,"stacking"?: string,"suggest"?: string | null,"updated_at"?: string,"valid_from"?: string | null,"valid_to"?: string | null,"value"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "concession_types_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "concession_types_paper_id_fkey"
      columns: ["paper_id"]
isOneToOne: false
      referencedRelation: "admission_papers"
      referencedColumns: ["id"]
    }
                  ]
                },"config_packs": {
                  Row: {
                    "checksum": string,"json": NonNullable<Json>,"name_bn": string,"name_en": string,"pack_id": string,"published_at": string,"version": string
                  }
                  ComputedFields: never
                  Insert: {
                    "checksum": string,"json": NonNullable<Json>,"name_bn": string,"name_en": string,"pack_id": string,"published_at"?: string,"version": string
                  }
                  Update: {
                    "checksum"?: string,"json"?: NonNullable<Json>,"name_bn"?: string,"name_en"?: string,"pack_id"?: string,"published_at"?: string,"version"?: string
                  }
                  Relationships: [
                    
                  ]
                },"config_versions": {
                  Row: {
                    "after": Json | null,"before": Json | null,"by_platform": boolean,"config_kind": string,"created_at": string,"created_by": string | null,"diff": Json | null,"id": string,"institution_id": string,"label": string | null,"object_key": string,"published_at": string | null,"published_by": string | null,"status": string,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "after"?: Json | null,"before"?: Json | null,"by_platform"?: boolean,"config_kind": string,"created_at"?: string,"created_by"?: string | null,"diff"?: Json | null,"id"?: string,"institution_id": string,"label"?: string | null,"object_key": string,"published_at"?: string | null,"published_by"?: string | null,"status"?: string,"version": number
                  }
                  Update: {
                    "after"?: Json | null,"before"?: Json | null,"by_platform"?: boolean,"config_kind"?: string,"created_at"?: string,"created_by"?: string | null,"diff"?: Json | null,"id"?: string,"institution_id"?: string,"label"?: string | null,"object_key"?: string,"published_at"?: string | null,"published_by"?: string | null,"status"?: string,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "config_versions_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"consent_events": {
                  Row: {
                    "action": string,"applied": boolean,"by_user": string | null,"channel": string,"consent_text_version_id": string | null,"contact_point_id": string,"created_at": string,"id": number,"institution_id": string,"ip_hash": string | null,"method": string,"note": string | null,"source_ref": string | null,"user_agent_short": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"applied"?: boolean,"by_user"?: string | null,"channel": string,"consent_text_version_id"?: string | null,"contact_point_id": string,"created_at"?: string,"id"?: never,"institution_id": string,"ip_hash"?: string | null,"method": string,"note"?: string | null,"source_ref"?: string | null,"user_agent_short"?: string | null
                  }
                  Update: {
                    "action"?: string,"applied"?: boolean,"by_user"?: string | null,"channel"?: string,"consent_text_version_id"?: string | null,"contact_point_id"?: string,"created_at"?: string,"id"?: never,"institution_id"?: string,"ip_hash"?: string | null,"method"?: string,"note"?: string | null,"source_ref"?: string | null,"user_agent_short"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "consent_events_consent_text_version_id_fkey"
      columns: ["consent_text_version_id"]
isOneToOne: false
      referencedRelation: "consent_texts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "consent_events_contact_point_id_fkey"
      columns: ["contact_point_id"]
isOneToOne: false
      referencedRelation: "contact_points"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "consent_events_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"consent_texts": {
                  Row: {
                    "channels": (string)[],"form_key": string,"id": string,"institution_id": string,"published_at": string,"text_bn": string,"text_en": string,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "channels"?: (string)[],"form_key": string,"id"?: string,"institution_id": string,"published_at"?: string,"text_bn": string,"text_en": string,"version": number
                  }
                  Update: {
                    "channels"?: (string)[],"form_key"?: string,"id"?: string,"institution_id"?: string,"published_at"?: string,"text_bn"?: string,"text_en"?: string,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "consent_texts_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"contact_consent": {
                  Row: {
                    "channel": string,"contact_point_id": string,"institution_id": string,"last_event_id": number | null,"last_method": string | null,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "channel": string,"contact_point_id": string,"institution_id": string,"last_event_id"?: number | null,"last_method"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "channel"?: string,"contact_point_id"?: string,"institution_id"?: string,"last_event_id"?: number | null,"last_method"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "contact_consent_contact_point_id_fkey"
      columns: ["contact_point_id"]
isOneToOne: false
      referencedRelation: "contact_points"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "contact_consent_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"contact_points": {
                  Row: {
                    "created_at": string,"id": string,"institution_id": string,"kind": string,"optout_token": string,"value_hash": string,"value_norm": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"institution_id": string,"kind": string,"optout_token"?: string,"value_hash": string,"value_norm"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"institution_id"?: string,"kind"?: string,"optout_token"?: string,"value_hash"?: string,"value_norm"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "contact_points_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"coupon_redemptions": {
                  Row: {
                    "amount": number,"coupon_id": string,"created_at": string,"id": string,"institution_id": string,"invoice_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount"?: number,"coupon_id": string,"created_at"?: string,"id"?: string,"institution_id": string,"invoice_id": string
                  }
                  Update: {
                    "amount"?: number,"coupon_id"?: string,"created_at"?: string,"id"?: string,"institution_id"?: string,"invoice_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "coupon_redemptions_coupon_id_fkey"
      columns: ["coupon_id"]
isOneToOne: false
      referencedRelation: "coupons"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "coupon_redemptions_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "coupon_redemptions_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "invoices"
      referencedColumns: ["id"]
    }
                  ]
                },"coupons": {
                  Row: {
                    "active": boolean,"code": string,"created_at": string,"created_by": string | null,"id": string,"kind": string,"max_per_institution": number | null,"max_total": number | null,"months": number | null,"new_only": boolean,"plans": (string)[] | null,"valid_from": string | null,"valid_to": string | null,"value": number
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"code": string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"kind": string,"max_per_institution"?: number | null,"max_total"?: number | null,"months"?: number | null,"new_only"?: boolean,"plans"?: (string)[] | null,"valid_from"?: string | null,"valid_to"?: string | null,"value": number
                  }
                  Update: {
                    "active"?: boolean,"code"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"kind"?: string,"max_per_institution"?: number | null,"max_total"?: number | null,"months"?: number | null,"new_only"?: boolean,"plans"?: (string)[] | null,"valid_from"?: string | null,"valid_to"?: string | null,"value"?: number
                  }
                  Relationships: [
                    
                  ]
                },"course_fees": {
                  Row: {
                    "amount": number,"course_id": string,"id": string,"institution_id": string,"is_active": boolean,"name": string,"sort_order": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"course_id": string,"id"?: string,"institution_id": string,"is_active"?: boolean,"name": string,"sort_order"?: number,"updated_at"?: string
                  }
                  Update: {
                    "amount"?: number,"course_id"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"name"?: string,"sort_order"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "course_fees_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "course_fees_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"courses": {
                  Row: {
                    "admission_fee": number | null,"branch_id": string | null,"category": string | null,"department_id": string | null,"description": string | null,"duration": string | null,"id": string,"institution_id": string,"is_active": boolean,"level_id": string | null,"name": string,"name_bn": string | null,"short_code": string | null,"sort_order": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "admission_fee"?: number | null,"branch_id"?: string | null,"category"?: string | null,"department_id"?: string | null,"description"?: string | null,"duration"?: string | null,"id"?: string,"institution_id": string,"is_active"?: boolean,"level_id"?: string | null,"name": string,"name_bn"?: string | null,"short_code"?: string | null,"sort_order"?: number,"updated_at"?: string
                  }
                  Update: {
                    "admission_fee"?: number | null,"branch_id"?: string | null,"category"?: string | null,"department_id"?: string | null,"description"?: string | null,"duration"?: string | null,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"level_id"?: string | null,"name"?: string,"name_bn"?: string | null,"short_code"?: string | null,"sort_order"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "courses_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "courses_department_id_fkey"
      columns: ["department_id"]
isOneToOne: false
      referencedRelation: "departments"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "courses_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "courses_level_id_fkey"
      columns: ["level_id"]
isOneToOne: false
      referencedRelation: "institution_levels"
      referencedColumns: ["id"]
    }
                  ]
                },"crash_reports": {
                  Row: {
                    "count": number,"first_seen": string,"id": string,"last_by": string | null,"last_seen": string,"message": string | null,"name": string,"notified_at": string | null,"screen": string | null,"signature": string,"solved_at": string | null,"solved_version": string | null,"solved_versions": (string)[] | null,"stack": string | null,"status": string,"users": (string)[],"versions": (string)[]
                  }
                  ComputedFields: never
                  Insert: {
                    "count"?: number,"first_seen"?: string,"id"?: string,"last_by"?: string | null,"last_seen"?: string,"message"?: string | null,"name": string,"notified_at"?: string | null,"screen"?: string | null,"signature": string,"solved_at"?: string | null,"solved_version"?: string | null,"solved_versions"?: (string)[] | null,"stack"?: string | null,"status"?: string,"users"?: (string)[],"versions"?: (string)[]
                  }
                  Update: {
                    "count"?: number,"first_seen"?: string,"id"?: string,"last_by"?: string | null,"last_seen"?: string,"message"?: string | null,"name"?: string,"notified_at"?: string | null,"screen"?: string | null,"signature"?: string,"solved_at"?: string | null,"solved_version"?: string | null,"solved_versions"?: (string)[] | null,"stack"?: string | null,"status"?: string,"users"?: (string)[],"versions"?: (string)[]
                  }
                  Relationships: [
                    
                  ]
                },"credit_adjustments": {
                  Row: {
                    "created_at": string,"created_by": string | null,"day": string,"id": string,"institution_id": string,"points": number,"reason": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"day": string,"id"?: string,"institution_id": string,"points": number,"reason": string,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"day"?: string,"id"?: string,"institution_id"?: string,"points"?: number,"reason"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "credit_adjustments_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"credit_cache": {
                  Row: {
                    "data": NonNullable<Json>,"institution_id": string,"key": string,"made_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "data": NonNullable<Json>,"institution_id": string,"key": string,"made_at"?: string
                  }
                  Update: {
                    "data"?: NonNullable<Json>,"institution_id"?: string,"key"?: string,"made_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "credit_cache_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"credit_ledger": {
                  Row: {
                    "created_at": string,"created_by": string | null,"delta": number,"expires_at": string | null,"id": string,"institution_id": string,"kind": string,"reason": string,"ref": string | null,"remaining": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"delta": number,"expires_at"?: string | null,"id"?: string,"institution_id": string,"kind": string,"reason": string,"ref"?: string | null,"remaining"?: number | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"delta"?: number,"expires_at"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"reason"?: string,"ref"?: string | null,"remaining"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "credit_ledger_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"credit_notes": {
                  Row: {
                    "amount": number,"created_at": string,"created_by": string | null,"id": string,"institution_id": string,"invoice_id": string | null,"kind": string,"number": string,"payment_id": string | null,"reason": string,"reference": string | null,"via": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id": string,"invoice_id"?: string | null,"kind": string,"number": string,"payment_id"?: string | null,"reason": string,"reference"?: string | null,"via"?: string | null
                  }
                  Update: {
                    "amount"?: number,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id"?: string,"invoice_id"?: string | null,"kind"?: string,"number"?: string,"payment_id"?: string | null,"reason"?: string,"reference"?: string | null,"via"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "credit_notes_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "credit_notes_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "invoices"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "credit_notes_payment_id_fkey"
      columns: ["payment_id"]
isOneToOne: false
      referencedRelation: "billing_payments"
      referencedColumns: ["id"]
    }
                  ]
                },"credit_packs": {
                  Row: {
                    "active": boolean,"credits": number,"id": string,"key": string,"kind": string,"name_bn": string,"name_en": string,"price_bdt": number,"sort": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"credits": number,"id"?: string,"key": string,"kind": string,"name_bn": string,"name_en": string,"price_bdt": number,"sort"?: number,"updated_at"?: string
                  }
                  Update: {
                    "active"?: boolean,"credits"?: number,"id"?: string,"key"?: string,"kind"?: string,"name_bn"?: string,"name_en"?: string,"price_bdt"?: number,"sort"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"credit_wallets": {
                  Row: {
                    "alerted": number | null,"balance": number,"included_at": string | null,"institution_id": string,"kind": string,"reference": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "alerted"?: number | null,"balance"?: number,"included_at"?: string | null,"institution_id": string,"kind": string,"reference"?: number,"updated_at"?: string
                  }
                  Update: {
                    "alerted"?: number | null,"balance"?: number,"included_at"?: string | null,"institution_id"?: string,"kind"?: string,"reference"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "credit_wallets_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"credit_winners": {
                  Row: {
                    "institution_id": string,"total": number,"user_id": string,"week_start": string
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"total": number,"user_id": string,"week_start": string
                  }
                  Update: {
                    "institution_id"?: string,"total"?: number,"user_id"?: string,"week_start"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "credit_winners_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"custom_field_defs": {
                  Row: {
                    "applies_to": Json | null,"archived_at": string | null,"config": NonNullable<Json>,"created_at": string,"created_by": string | null,"entity": string,"help_bn": string | null,"help_en": string | null,"id": string,"institution_id": string,"is_searchable": boolean,"is_sensitive": boolean,"is_unique": boolean,"key": string,"label_bn": string,"label_en": string,"show_on_card": boolean,"sort": number,"type": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "applies_to"?: Json | null,"archived_at"?: string | null,"config"?: NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"entity": string,"help_bn"?: string | null,"help_en"?: string | null,"id"?: string,"institution_id": string,"is_searchable"?: boolean,"is_sensitive"?: boolean,"is_unique"?: boolean,"key": string,"label_bn": string,"label_en": string,"show_on_card"?: boolean,"sort"?: number,"type": string,"updated_at"?: string
                  }
                  Update: {
                    "applies_to"?: Json | null,"archived_at"?: string | null,"config"?: NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"entity"?: string,"help_bn"?: string | null,"help_en"?: string | null,"id"?: string,"institution_id"?: string,"is_searchable"?: boolean,"is_sensitive"?: boolean,"is_unique"?: boolean,"key"?: string,"label_bn"?: string,"label_en"?: string,"show_on_card"?: boolean,"sort"?: number,"type"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "custom_field_defs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"deletion_certificates": {
                  Row: {
                    "account_owner": Json | null,"deleted_institution_id": string,"finished_at": string,"id": string,"institution_name": string,"lifecycle": NonNullable<Json>,"manifest_sha256": string,"requested_by": string | null,"row_counts": NonNullable<Json>,"started_at": string,"storage_objects": number
                  }
                  ComputedFields: never
                  Insert: {
                    "account_owner"?: Json | null,"deleted_institution_id": string,"finished_at"?: string,"id"?: string,"institution_name": string,"lifecycle": NonNullable<Json>,"manifest_sha256": string,"requested_by"?: string | null,"row_counts": NonNullable<Json>,"started_at": string,"storage_objects"?: number
                  }
                  Update: {
                    "account_owner"?: Json | null,"deleted_institution_id"?: string,"finished_at"?: string,"id"?: string,"institution_name"?: string,"lifecycle"?: NonNullable<Json>,"manifest_sha256"?: string,"requested_by"?: string | null,"row_counts"?: NonNullable<Json>,"started_at"?: string,"storage_objects"?: number
                  }
                  Relationships: [
                    
                  ]
                },"departments": {
                  Row: {
                    "branch_id": string | null,"code": string | null,"created_at": string,"id": string,"institution_id": string,"is_active": boolean,"level_id": string | null,"name": string,"sort_order": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "branch_id"?: string | null,"code"?: string | null,"created_at"?: string,"id"?: string,"institution_id": string,"is_active"?: boolean,"level_id"?: string | null,"name": string,"sort_order"?: number,"updated_at"?: string
                  }
                  Update: {
                    "branch_id"?: string | null,"code"?: string | null,"created_at"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"level_id"?: string | null,"name"?: string,"sort_order"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "departments_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "departments_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "departments_level_id_fkey"
      columns: ["level_id"]
isOneToOne: false
      referencedRelation: "institution_levels"
      referencedColumns: ["id"]
    }
                  ]
                },"disposable_email_domains": {
                  Row: {
                    "domain": string
                  }
                  ComputedFields: never
                  Insert: {
                    "domain": string
                  }
                  Update: {
                    "domain"?: string
                  }
                  Relationships: [
                    
                  ]
                },"document_templates": {
                  Row: {
                    "blocks": NonNullable<Json>,"copies": number,"doc_type": string,"id": string,"institution_id": string,"language": string,"page": string,"published_at": string | null,"published_by": string | null,"signature_path": string | null,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "blocks": NonNullable<Json>,"copies"?: number,"doc_type": string,"id"?: string,"institution_id": string,"language"?: string,"page"?: string,"published_at"?: string | null,"published_by"?: string | null,"signature_path"?: string | null,"version"?: number
                  }
                  Update: {
                    "blocks"?: NonNullable<Json>,"copies"?: number,"doc_type"?: string,"id"?: string,"institution_id"?: string,"language"?: string,"page"?: string,"published_at"?: string | null,"published_by"?: string | null,"signature_path"?: string | null,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "document_templates_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"email_batches": {
                  Row: {
                    "attachments": NonNullable<Json>,"body": string,"cancelled_at": string | null,"category": string,"created_at": string,"created_by": string | null,"filter_label": string | null,"group_key": string,"id": string,"institution_id": string,"subject": string,"total": number
                  }
                  ComputedFields: never
                  Insert: {
                    "attachments"?: NonNullable<Json>,"body": string,"cancelled_at"?: string | null,"category"?: string,"created_at"?: string,"created_by"?: string | null,"filter_label"?: string | null,"group_key": string,"id"?: string,"institution_id": string,"subject": string,"total"?: number
                  }
                  Update: {
                    "attachments"?: NonNullable<Json>,"body"?: string,"cancelled_at"?: string | null,"category"?: string,"created_at"?: string,"created_by"?: string | null,"filter_label"?: string | null,"group_key"?: string,"id"?: string,"institution_id"?: string,"subject"?: string,"total"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "email_batches_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"email_events": {
                  Row: {
                    "created_at": string,"email": string,"event_id": string | null,"id": number,"institution_id": string,"kind": string,"message_id": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"email": string,"event_id"?: string | null,"id"?: never,"institution_id": string,"kind": string,"message_id"?: number | null
                  }
                  Update: {
                    "created_at"?: string,"email"?: string,"event_id"?: string | null,"id"?: never,"institution_id"?: string,"kind"?: string,"message_id"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "email_events_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "email_events_message_id_fkey"
      columns: ["message_id"]
isOneToOne: false
      referencedRelation: "email_messages"
      referencedColumns: ["id"]
    }
                  ]
                },"email_files": {
                  Row: {
                    "created_at": string,"created_by": string | null,"id": string,"institution_id": string,"mime": string,"name": string,"size_bytes": number,"storage_path": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id": string,"mime": string,"name": string,"size_bytes": number,"storage_path": string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id"?: string,"mime"?: string,"name"?: string,"size_bytes"?: number,"storage_path"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "email_files_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"email_messages": {
                  Row: {
                    "attachments": NonNullable<Json>,"batch_id": string | null,"body": string,"category": string,"cc_email": string | null,"clicked_at": string | null,"created_at": string,"created_by": string | null,"delivery": string | null,"delivery_note": string | null,"done_at": string | null,"error": string | null,"http_status": number | null,"id": number,"institution_id": string,"is_test": boolean,"lead_id": string | null,"ledger_id": number | null,"not_before": string | null,"opened_at": string | null,"provider_id": string | null,"provider_message_id": string | null,"request_id": number | null,"response": string | null,"sent_at": string | null,"status": string,"subject": string,"template_id": string | null,"to_email": string,"tries": number,"via_worker": boolean,"worker_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "attachments"?: NonNullable<Json>,"batch_id"?: string | null,"body": string,"category"?: string,"cc_email"?: string | null,"clicked_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"delivery"?: string | null,"delivery_note"?: string | null,"done_at"?: string | null,"error"?: string | null,"http_status"?: number | null,"id"?: never,"institution_id": string,"is_test"?: boolean,"lead_id"?: string | null,"ledger_id"?: number | null,"not_before"?: string | null,"opened_at"?: string | null,"provider_id"?: string | null,"provider_message_id"?: string | null,"request_id"?: number | null,"response"?: string | null,"sent_at"?: string | null,"status"?: string,"subject": string,"template_id"?: string | null,"to_email": string,"tries"?: number,"via_worker"?: boolean,"worker_at"?: string | null
                  }
                  Update: {
                    "attachments"?: NonNullable<Json>,"batch_id"?: string | null,"body"?: string,"category"?: string,"cc_email"?: string | null,"clicked_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"delivery"?: string | null,"delivery_note"?: string | null,"done_at"?: string | null,"error"?: string | null,"http_status"?: number | null,"id"?: never,"institution_id"?: string,"is_test"?: boolean,"lead_id"?: string | null,"ledger_id"?: number | null,"not_before"?: string | null,"opened_at"?: string | null,"provider_id"?: string | null,"provider_message_id"?: string | null,"request_id"?: number | null,"response"?: string | null,"sent_at"?: string | null,"status"?: string,"subject"?: string,"template_id"?: string | null,"to_email"?: string,"tries"?: number,"via_worker"?: boolean,"worker_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "email_messages_batch_id_fkey"
      columns: ["batch_id"]
isOneToOne: false
      referencedRelation: "email_batches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "email_messages_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "email_messages_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "email_messages_ledger_id_fkey"
      columns: ["ledger_id"]
isOneToOne: false
      referencedRelation: "message_ledger"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "email_messages_provider_id_fkey"
      columns: ["provider_id"]
isOneToOne: false
      referencedRelation: "email_providers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "email_messages_template_id_fkey"
      columns: ["template_id"]
isOneToOne: false
      referencedRelation: "message_templates"
      referencedColumns: ["id"]
    }
                  ]
                },"email_providers": {
                  Row: {
                    "created_at": string,"domain_checked_at": string | null,"domain_checks": Json | null,"from_address": string,"from_name": string,"id": string,"institution_id": string,"is_active": boolean,"key_hint": string | null,"kind": string,"reply_to": string | null,"smtp_host": string | null,"smtp_port": number | null,"smtp_user": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"domain_checked_at"?: string | null,"domain_checks"?: Json | null,"from_address": string,"from_name": string,"id"?: string,"institution_id": string,"is_active"?: boolean,"key_hint"?: string | null,"kind": string,"reply_to"?: string | null,"smtp_host"?: string | null,"smtp_port"?: number | null,"smtp_user"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"domain_checked_at"?: string | null,"domain_checks"?: Json | null,"from_address"?: string,"from_name"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"key_hint"?: string | null,"kind"?: string,"reply_to"?: string | null,"smtp_host"?: string | null,"smtp_port"?: number | null,"smtp_user"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "email_providers_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"email_suppressions": {
                  Row: {
                    "created_at": string,"created_by": string | null,"email": string,"institution_id": string,"reason": string,"until": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"email": string,"institution_id": string,"reason": string,"until"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"email"?: string,"institution_id"?: string,"reason"?: string,"until"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "email_suppressions_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"event_staff": {
                  Row: {
                    "event_id": string,"institution_id": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "event_id": string,"institution_id": string,"user_id": string
                  }
                  Update: {
                    "event_id"?: string,"institution_id"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "event_staff_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "events"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "event_staff_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"events": {
                  Row: {
                    "academic_year_id": string | null,"assign_mode": string,"campaign_id": string | null,"capture_fields": (string)[],"closed_at": string | null,"code": string,"cost": number,"cost_items": NonNullable<Json>,"course_ids": (string)[],"created_at": string,"created_by": string | null,"end_at": string,"follow_call_at": string | null,"follow_hot_today": boolean,"follow_sms": string | null,"id": string,"institution_id": string,"map_link": string | null,"name": string,"notes": string | null,"qr_enabled": boolean,"source_id": string | null,"start_at": string,"status": string,"updated_at": string,"venue": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "academic_year_id"?: string | null,"assign_mode"?: string,"campaign_id"?: string | null,"capture_fields"?: (string)[],"closed_at"?: string | null,"code": string,"cost"?: number,"cost_items"?: NonNullable<Json>,"course_ids"?: (string)[],"created_at"?: string,"created_by"?: string | null,"end_at": string,"follow_call_at"?: string | null,"follow_hot_today"?: boolean,"follow_sms"?: string | null,"id"?: string,"institution_id": string,"map_link"?: string | null,"name": string,"notes"?: string | null,"qr_enabled"?: boolean,"source_id"?: string | null,"start_at": string,"status"?: string,"updated_at"?: string,"venue"?: string | null
                  }
                  Update: {
                    "academic_year_id"?: string | null,"assign_mode"?: string,"campaign_id"?: string | null,"capture_fields"?: (string)[],"closed_at"?: string | null,"code"?: string,"cost"?: number,"cost_items"?: NonNullable<Json>,"course_ids"?: (string)[],"created_at"?: string,"created_by"?: string | null,"end_at"?: string,"follow_call_at"?: string | null,"follow_hot_today"?: boolean,"follow_sms"?: string | null,"id"?: string,"institution_id"?: string,"map_link"?: string | null,"name"?: string,"notes"?: string | null,"qr_enabled"?: boolean,"source_id"?: string | null,"start_at"?: string,"status"?: string,"updated_at"?: string,"venue"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "events_academic_year_id_fkey"
      columns: ["academic_year_id"]
isOneToOne: false
      referencedRelation: "academic_years"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "events_campaign_id_fkey"
      columns: ["campaign_id"]
isOneToOne: false
      referencedRelation: "campaigns"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "events_follow_sms_fkey"
      columns: ["follow_sms"]
isOneToOne: false
      referencedRelation: "message_templates"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "events_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "events_source_id_fkey"
      columns: ["source_id"]
isOneToOne: false
      referencedRelation: "lead_sources"
      referencedColumns: ["id"]
    }
                  ]
                },"export_jobs": {
                  Row: {
                    "created_at": string,"download_count": number,"error": string | null,"expires_at": string | null,"format": string,"id": string,"institution_id": string,"parts": NonNullable<Json>,"progress": number,"ready_at": string | null,"requested_by": string,"row_counts": NonNullable<Json>,"scope": NonNullable<Json>,"started_at": string | null,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"download_count"?: number,"error"?: string | null,"expires_at"?: string | null,"format"?: string,"id"?: string,"institution_id": string,"parts"?: NonNullable<Json>,"progress"?: number,"ready_at"?: string | null,"requested_by": string,"row_counts"?: NonNullable<Json>,"scope"?: NonNullable<Json>,"started_at"?: string | null,"status"?: string
                  }
                  Update: {
                    "created_at"?: string,"download_count"?: number,"error"?: string | null,"expires_at"?: string | null,"format"?: string,"id"?: string,"institution_id"?: string,"parts"?: NonNullable<Json>,"progress"?: number,"ready_at"?: string | null,"requested_by"?: string,"row_counts"?: NonNullable<Json>,"scope"?: NonNullable<Json>,"started_at"?: string | null,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "export_jobs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"export_logs": {
                  Row: {
                    "columns": (string)[],"created_at": string,"device": string | null,"filters": NonNullable<Json>,"id": string,"institution_id": string,"row_count": number,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "columns"?: (string)[],"created_at"?: string,"device"?: string | null,"filters"?: NonNullable<Json>,"id"?: string,"institution_id": string,"row_count": number,"user_id"?: string | null
                  }
                  Update: {
                    "columns"?: (string)[],"created_at"?: string,"device"?: string | null,"filters"?: NonNullable<Json>,"id"?: string,"institution_id"?: string,"row_count"?: number,"user_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "export_logs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"external_applications": {
                  Row: {
                    "application_no": string | null,"applied_on": string | null,"choices": NonNullable<Json>,"confirmation_fee_paid": boolean,"created_at": string,"deadline_on": string | null,"id": string,"institution_id": string,"lead_id": string,"note": string | null,"portal": string,"portal_name": string | null,"result": string,"roll": string | null,"round": number,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "application_no"?: string | null,"applied_on"?: string | null,"choices"?: NonNullable<Json>,"confirmation_fee_paid"?: boolean,"created_at"?: string,"deadline_on"?: string | null,"id"?: string,"institution_id": string,"lead_id": string,"note"?: string | null,"portal": string,"portal_name"?: string | null,"result"?: string,"roll"?: string | null,"round"?: number,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "application_no"?: string | null,"applied_on"?: string | null,"choices"?: NonNullable<Json>,"confirmation_fee_paid"?: boolean,"created_at"?: string,"deadline_on"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string,"note"?: string | null,"portal"?: string,"portal_name"?: string | null,"result"?: string,"roll"?: string | null,"round"?: number,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "external_applications_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "external_applications_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"feature_flag_people": {
                  Row: {
                    "created_at": string,"flag_key": string,"id": string,"role_key": string | null,"target_institution": string,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"flag_key": string,"id"?: string,"role_key"?: string | null,"target_institution": string,"user_id"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"flag_key"?: string,"id"?: string,"role_key"?: string | null,"target_institution"?: string,"user_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "feature_flag_people_flag_key_fkey"
      columns: ["flag_key"]
isOneToOne: false
      referencedRelation: "feature_flags"
      referencedColumns: ["key"]
    },{
      foreignKeyName: "feature_flag_people_target_institution_fkey"
      columns: ["target_institution"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"feature_flag_targets": {
                  Row: {
                    "enabled": boolean,"flag_key": string,"target_institution": string
                  }
                  ComputedFields: never
                  Insert: {
                    "enabled": boolean,"flag_key": string,"target_institution": string
                  }
                  Update: {
                    "enabled"?: boolean,"flag_key"?: string,"target_institution"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "feature_flag_targets_flag_key_fkey"
      columns: ["flag_key"]
isOneToOne: false
      referencedRelation: "feature_flags"
      referencedColumns: ["key"]
    },{
      foreignKeyName: "feature_flag_targets_target_institution_fkey"
      columns: ["target_institution"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"feature_flags": {
                  Row: {
                    "description": string,"key": string,"killed": boolean,"percent": number,"state": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "description"?: string,"key": string,"killed"?: boolean,"percent"?: number,"state"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "description"?: string,"key"?: string,"killed"?: boolean,"percent"?: number,"state"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    
                  ]
                },"fee_discounts": {
                  Row: {
                    "amount": number,"concession_type_id": string | null,"course_id": string,"decided_at": string | null,"decided_by": string | null,"decision_note": string | null,"expires_at": string | null,"expiry_told": boolean,"fee_id": string | null,"fee_name": string | null,"id": string,"institution_id": string,"kind": string,"lead_id": string,"negotiation_id": string,"note": string | null,"percent_after": number,"reason": string | null,"requested_at": string,"requested_by": string | null,"status": string,"value": number
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"concession_type_id"?: string | null,"course_id": string,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"expires_at"?: string | null,"expiry_told"?: boolean,"fee_id"?: string | null,"fee_name"?: string | null,"id"?: string,"institution_id": string,"kind": string,"lead_id": string,"negotiation_id": string,"note"?: string | null,"percent_after": number,"reason"?: string | null,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"value": number
                  }
                  Update: {
                    "amount"?: number,"concession_type_id"?: string | null,"course_id"?: string,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"expires_at"?: string | null,"expiry_told"?: boolean,"fee_id"?: string | null,"fee_name"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"lead_id"?: string,"negotiation_id"?: string,"note"?: string | null,"percent_after"?: number,"reason"?: string | null,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"value"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "fee_discounts_concession_type_id_fkey"
      columns: ["concession_type_id"]
isOneToOne: false
      referencedRelation: "concession_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fee_discounts_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fee_discounts_fee_id_fkey"
      columns: ["fee_id"]
isOneToOne: false
      referencedRelation: "course_fees"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fee_discounts_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fee_discounts_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fee_discounts_negotiation_id_fkey"
      columns: ["negotiation_id"]
isOneToOne: false
      referencedRelation: "lead_negotiations"
      referencedColumns: ["id"]
    }
                  ]
                },"fee_payments": {
                  Row: {
                    "amount": number,"college_receipt_no": string | null,"course_id": string | null,"created_at": string,"custom": NonNullable<Json>,"id": string,"institution_id": string,"kind": string,"lead_id": string,"method": string,"note": string | null,"paid_at": string,"receipt_no": string,"received_by": string | null,"request_id": string | null,"txn_id": string | null,"void_reason": string | null,"voided_at": string | null,"voided_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"college_receipt_no"?: string | null,"course_id"?: string | null,"created_at"?: string,"custom"?: NonNullable<Json>,"id"?: string,"institution_id": string,"kind"?: string,"lead_id": string,"method": string,"note"?: string | null,"paid_at"?: string,"receipt_no": string,"received_by"?: string | null,"request_id"?: string | null,"txn_id"?: string | null,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Update: {
                    "amount"?: number,"college_receipt_no"?: string | null,"course_id"?: string | null,"created_at"?: string,"custom"?: NonNullable<Json>,"id"?: string,"institution_id"?: string,"kind"?: string,"lead_id"?: string,"method"?: string,"note"?: string | null,"paid_at"?: string,"receipt_no"?: string,"received_by"?: string | null,"request_id"?: string | null,"txn_id"?: string | null,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "fee_payments_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fee_payments_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "fee_payments_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"feedback": {
                  Row: {
                    "created_at": string,"files": NonNullable<Json>,"from_institution": string | null,"id": string,"info": NonNullable<Json>,"kind": string,"message": string,"replied_at": string | null,"reply": string | null,"solved_at": string | null,"solved_by": string | null,"status": string,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"files"?: NonNullable<Json>,"from_institution"?: string | null,"id"?: string,"info"?: NonNullable<Json>,"kind": string,"message": string,"replied_at"?: string | null,"reply"?: string | null,"solved_at"?: string | null,"solved_by"?: string | null,"status"?: string,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"files"?: NonNullable<Json>,"from_institution"?: string | null,"id"?: string,"info"?: NonNullable<Json>,"kind"?: string,"message"?: string,"replied_at"?: string | null,"reply"?: string | null,"solved_at"?: string | null,"solved_by"?: string | null,"status"?: string,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "feedback_from_institution_fkey"
      columns: ["from_institution"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"feedback_messages": {
                  Row: {
                    "author": string | null,"body": string,"chat_user": string,"created_at": string,"deleted": boolean,"files": NonNullable<Json>,"from_institution": string | null,"id": string,"kind": string,"reactions": NonNullable<Json>,"reply_to": string | null,"topic_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "author"?: string | null,"body"?: string,"chat_user": string,"created_at"?: string,"deleted"?: boolean,"files"?: NonNullable<Json>,"from_institution"?: string | null,"id"?: string,"kind"?: string,"reactions"?: NonNullable<Json>,"reply_to"?: string | null,"topic_id"?: string | null
                  }
                  Update: {
                    "author"?: string | null,"body"?: string,"chat_user"?: string,"created_at"?: string,"deleted"?: boolean,"files"?: NonNullable<Json>,"from_institution"?: string | null,"id"?: string,"kind"?: string,"reactions"?: NonNullable<Json>,"reply_to"?: string | null,"topic_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "feedback_messages_from_institution_fkey"
      columns: ["from_institution"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "feedback_messages_reply_to_fkey"
      columns: ["reply_to"]
isOneToOne: false
      referencedRelation: "feedback_messages"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "feedback_messages_topic_id_fkey"
      columns: ["topic_id"]
isOneToOne: false
      referencedRelation: "feedback"
      referencedColumns: ["id"]
    }
                  ]
                },"feedback_reads": {
                  Row: {
                    "chat_user": string,"read_up_to": string,"reader": string
                  }
                  ComputedFields: never
                  Insert: {
                    "chat_user": string,"read_up_to"?: string,"reader": string
                  }
                  Update: {
                    "chat_user"?: string,"read_up_to"?: string,"reader"?: string
                  }
                  Relationships: [
                    
                  ]
                },"follow_ups": {
                  Row: {
                    "call_id": string | null,"completed_at": string | null,"completed_by": string | null,"created_at": string,"created_by": string | null,"due_at": string,"id": string,"institution_id": string,"late_reminded_at": string | null,"lead_id": string,"note": string | null,"purpose": string | null,"reminded_at": string | null,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "call_id"?: string | null,"completed_at"?: string | null,"completed_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"due_at": string,"id"?: string,"institution_id": string,"late_reminded_at"?: string | null,"lead_id": string,"note"?: string | null,"purpose"?: string | null,"reminded_at"?: string | null,"status"?: string
                  }
                  Update: {
                    "call_id"?: string | null,"completed_at"?: string | null,"completed_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"due_at"?: string,"id"?: string,"institution_id"?: string,"late_reminded_at"?: string | null,"lead_id"?: string,"note"?: string | null,"purpose"?: string | null,"reminded_at"?: string | null,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "follow_ups_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "follow_ups_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"form_layouts": {
                  Row: {
                    "form_key": string,"id": string,"institution_id": string,"layout": NonNullable<Json>,"level_id": string | null,"status": string,"updated_at": string,"updated_by": string | null,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "form_key": string,"id"?: string,"institution_id": string,"layout": NonNullable<Json>,"level_id"?: string | null,"status"?: string,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
                  }
                  Update: {
                    "form_key"?: string,"id"?: string,"institution_id"?: string,"layout"?: NonNullable<Json>,"level_id"?: string | null,"status"?: string,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "form_layouts_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "form_layouts_level_id_fkey"
      columns: ["level_id"]
isOneToOne: false
      referencedRelation: "institution_levels"
      referencedColumns: ["id"]
    }
                  ]
                },"form_verifications": {
                  Row: {
                    "code_hash": string,"created_at": string,"entry_id": string,"expires_at": string,"id": string,"institution_id": string,"ledger_id": number | null,"phone_norm": string,"sent_at": string,"sent_count": number,"tries": number
                  }
                  ComputedFields: never
                  Insert: {
                    "code_hash": string,"created_at"?: string,"entry_id": string,"expires_at": string,"id"?: string,"institution_id": string,"ledger_id"?: number | null,"phone_norm": string,"sent_at"?: string,"sent_count"?: number,"tries"?: number
                  }
                  Update: {
                    "code_hash"?: string,"created_at"?: string,"entry_id"?: string,"expires_at"?: string,"id"?: string,"institution_id"?: string,"ledger_id"?: number | null,"phone_norm"?: string,"sent_at"?: string,"sent_count"?: number,"tries"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "form_verifications_entry_id_fkey"
      columns: ["entry_id"]
isOneToOne: false
      referencedRelation: "public_form_entries"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "form_verifications_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"held_calls": {
                  Row: {
                    "called_at": string,"created_at": string,"device_call_id": string,"device_id": string,"direction": string,"duration_sec": number | null,"id": number,"institution_id": string,"phone_hash": string,"sim_label": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "called_at": string,"created_at"?: string,"device_call_id": string,"device_id": string,"direction": string,"duration_sec"?: number | null,"id"?: never,"institution_id": string,"phone_hash": string,"sim_label"?: string | null,"user_id": string
                  }
                  Update: {
                    "called_at"?: string,"created_at"?: string,"device_call_id"?: string,"device_id"?: string,"direction"?: string,"duration_sec"?: number | null,"id"?: never,"institution_id"?: string,"phone_hash"?: string,"sim_label"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "held_calls_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"help_articles": {
                  Row: {
                    "body_bn": string,"body_en": string,"category": string,"key": string,"min_version_code": number,"module_key": string | null,"roles": (string)[],"status": string,"tags": (string)[],"title_bn": string,"title_en": string,"updated_at": string,"version": number,"video_url": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "body_bn"?: string,"body_en"?: string,"category": string,"key": string,"min_version_code"?: number,"module_key"?: string | null,"roles"?: (string)[],"status"?: string,"tags"?: (string)[],"title_bn": string,"title_en": string,"updated_at"?: string,"version"?: number,"video_url"?: string | null
                  }
                  Update: {
                    "body_bn"?: string,"body_en"?: string,"category"?: string,"key"?: string,"min_version_code"?: number,"module_key"?: string | null,"roles"?: (string)[],"status"?: string,"tags"?: (string)[],"title_bn"?: string,"title_en"?: string,"updated_at"?: string,"version"?: number,"video_url"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "help_articles_module_key_fkey"
      columns: ["module_key"]
isOneToOne: false
      referencedRelation: "modules"
      referencedColumns: ["key"]
    }
                  ]
                },"help_feedback": {
                  Row: {
                    "article_key": string,"comment": string | null,"created_at": string,"helpful": boolean,"id": number,"institution_id": string,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "article_key": string,"comment"?: string | null,"created_at"?: string,"helpful": boolean,"id"?: never,"institution_id": string,"user_id"?: string | null
                  }
                  Update: {
                    "article_key"?: string,"comment"?: string | null,"created_at"?: string,"helpful"?: boolean,"id"?: never,"institution_id"?: string,"user_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "help_feedback_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"help_notes": {
                  Row: {
                    "body_bn": string,"body_en": string,"id": string,"institution_id": string,"roles": (string)[],"status": string,"title_bn": string,"title_en": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "body_bn"?: string,"body_en"?: string,"id"?: string,"institution_id": string,"roles"?: (string)[],"status"?: string,"title_bn": string,"title_en": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "body_bn"?: string,"body_en"?: string,"id"?: string,"institution_id"?: string,"roles"?: (string)[],"status"?: string,"title_bn"?: string,"title_en"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "help_notes_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"help_tips": {
                  Row: {
                    "article_key": string | null,"body_bn": string,"body_en": string,"status": string,"tip_key": string,"title_bn": string,"title_en": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "article_key"?: string | null,"body_bn": string,"body_en": string,"status"?: string,"tip_key": string,"title_bn": string,"title_en": string,"updated_at"?: string
                  }
                  Update: {
                    "article_key"?: string | null,"body_bn"?: string,"body_en"?: string,"status"?: string,"tip_key"?: string,"title_bn"?: string,"title_en"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "help_tips_article_key_fkey"
      columns: ["article_key"]
isOneToOne: false
      referencedRelation: "help_articles"
      referencedColumns: ["key"]
    }
                  ]
                },"help_tours": {
                  Row: {
                    "key": string,"roles": (string)[],"screen": string | null,"status": string,"steps": NonNullable<Json>,"updated_at": string,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "key": string,"roles"?: (string)[],"screen"?: string | null,"status"?: string,"steps": NonNullable<Json>,"updated_at"?: string,"version"?: number
                  }
                  Update: {
                    "key"?: string,"roles"?: (string)[],"screen"?: string | null,"status"?: string,"steps"?: NonNullable<Json>,"updated_at"?: string,"version"?: number
                  }
                  Relationships: [
                    
                  ]
                },"holidays": {
                  Row: {
                    "closes": string | null,"created_at": string,"created_by": string | null,"end_date": string,"id": string,"institution_id": string,"is_active": boolean,"kind": string,"name": string,"opens": string | null,"start_date": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "closes"?: string | null,"created_at"?: string,"created_by"?: string | null,"end_date": string,"id"?: string,"institution_id": string,"is_active"?: boolean,"kind"?: string,"name": string,"opens"?: string | null,"start_date": string,"updated_at"?: string
                  }
                  Update: {
                    "closes"?: string | null,"created_at"?: string,"created_by"?: string | null,"end_date"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"kind"?: string,"name"?: string,"opens"?: string | null,"start_date"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "holidays_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"import_batches": {
                  Row: {
                    "created_at": string,"created_by": string | null,"created_count": number,"error_count": number,"file_name": string,"id": string,"institution_id": string,"kept_count": number | null,"options": NonNullable<Json>,"removed_count": number | null,"rows_done": number,"share_next": number,"skipped_count": number,"undone_at": string | null,"undone_by": string | null,"updated_count": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"created_count"?: number,"error_count"?: number,"file_name": string,"id"?: string,"institution_id": string,"kept_count"?: number | null,"options"?: NonNullable<Json>,"removed_count"?: number | null,"rows_done"?: number,"share_next"?: number,"skipped_count"?: number,"undone_at"?: string | null,"undone_by"?: string | null,"updated_count"?: number
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"created_count"?: number,"error_count"?: number,"file_name"?: string,"id"?: string,"institution_id"?: string,"kept_count"?: number | null,"options"?: NonNullable<Json>,"removed_count"?: number | null,"rows_done"?: number,"share_next"?: number,"skipped_count"?: number,"undone_at"?: string | null,"undone_by"?: string | null,"updated_count"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "import_batches_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"inbound_channels": {
                  Row: {
                    "channel": string,"created_at": string,"institution_id": string,"last_received_at": string | null,"last_report_at": string | null,"token": string
                  }
                  ComputedFields: never
                  Insert: {
                    "channel": string,"created_at"?: string,"institution_id": string,"last_received_at"?: string | null,"last_report_at"?: string | null,"token"?: string
                  }
                  Update: {
                    "channel"?: string,"created_at"?: string,"institution_id"?: string,"last_received_at"?: string | null,"last_report_at"?: string | null,"token"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "inbound_channels_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"inbound_messages": {
                  Row: {
                    "body": string,"channel": string,"from_point_id": string | null,"id": string,"institution_id": string,"lead_id": string | null,"matched_keyword": string | null,"provider_msg_id": string,"received_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "body": string,"channel": string,"from_point_id"?: string | null,"id"?: string,"institution_id": string,"lead_id"?: string | null,"matched_keyword"?: string | null,"provider_msg_id": string,"received_at"?: string
                  }
                  Update: {
                    "body"?: string,"channel"?: string,"from_point_id"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string | null,"matched_keyword"?: string | null,"provider_msg_id"?: string,"received_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "inbound_messages_from_point_id_fkey"
      columns: ["from_point_id"]
isOneToOne: false
      referencedRelation: "contact_points"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inbound_messages_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"institution_levels": {
                  Row: {
                    "created_at": string,"id": string,"institution_id": string,"institution_type": string,"key": string,"name": string,"pack_applied_at": string | null,"pack_id": string | null,"pack_version": string | null,"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"institution_id": string,"institution_type": string,"key": string,"name": string,"pack_applied_at"?: string | null,"pack_id"?: string | null,"pack_version"?: string | null,"sort"?: number
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"institution_id"?: string,"institution_type"?: string,"key"?: string,"name"?: string,"pack_applied_at"?: string | null,"pack_id"?: string | null,"pack_version"?: string | null,"sort"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "institution_levels_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "institution_levels_pack_id_pack_version_fkey"
      columns: ["pack_id","pack_version"]
isOneToOne: false
      referencedRelation: "config_packs"
      referencedColumns: ["pack_id","version"]
    }
                  ]
                },"institution_modules": {
                  Row: {
                    "changed_at": string,"changed_by": string | null,"enabled": boolean,"institution_id": string,"module_key": string,"plan_allowed": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "changed_at"?: string,"changed_by"?: string | null,"enabled": boolean,"institution_id": string,"module_key": string,"plan_allowed"?: boolean
                  }
                  Update: {
                    "changed_at"?: string,"changed_by"?: string | null,"enabled"?: boolean,"institution_id"?: string,"module_key"?: string,"plan_allowed"?: boolean
                  }
                  Relationships: [
                    {
      foreignKeyName: "institution_modules_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "institution_modules_module_key_fkey"
      columns: ["module_key"]
isOneToOne: false
      referencedRelation: "modules"
      referencedColumns: ["key"]
    }
                  ]
                },"institutions": {
                  Row: {
                    "account_owner_id": string | null,"address": string | null,"closing_at": string | null,"created_at": string,"created_by": string | null,"district": string | null,"email": string | null,"id": string,"is_practice": boolean,"last_used_at": string | null,"name": string,"name_bn": string | null,"onboarding_finished_at": string | null,"paid_until": string | null,"phone": string | null,"practice_of": string | null,"receipt_name": string | null,"slug": string,"status": string,"status_before_closing": string | null,"status_changed_at": string,"time_zone": string,"trial_ends_at": string | null,"updated_at": string,"web_enabled": boolean,"website": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "account_owner_id"?: string | null,"address"?: string | null,"closing_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"district"?: string | null,"email"?: string | null,"id"?: string,"is_practice"?: boolean,"last_used_at"?: string | null,"name": string,"name_bn"?: string | null,"onboarding_finished_at"?: string | null,"paid_until"?: string | null,"phone"?: string | null,"practice_of"?: string | null,"receipt_name"?: string | null,"slug": string,"status"?: string,"status_before_closing"?: string | null,"status_changed_at"?: string,"time_zone"?: string,"trial_ends_at"?: string | null,"updated_at"?: string,"web_enabled"?: boolean,"website"?: string | null
                  }
                  Update: {
                    "account_owner_id"?: string | null,"address"?: string | null,"closing_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"district"?: string | null,"email"?: string | null,"id"?: string,"is_practice"?: boolean,"last_used_at"?: string | null,"name"?: string,"name_bn"?: string | null,"onboarding_finished_at"?: string | null,"paid_until"?: string | null,"phone"?: string | null,"practice_of"?: string | null,"receipt_name"?: string | null,"slug"?: string,"status"?: string,"status_before_closing"?: string | null,"status_changed_at"?: string,"time_zone"?: string,"trial_ends_at"?: string | null,"updated_at"?: string,"web_enabled"?: boolean,"website"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "institutions_practice_of_fkey"
      columns: ["practice_of"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"invitations": {
                  Row: {
                    "accepted_at": string | null,"accepted_by": string | null,"code_hash": string,"created_at": string,"created_by": string,"expires_at": string,"id": string,"institution_id": string,"language": string,"last_sent_at": string | null,"max_uses": number,"method": string,"name_hint": string | null,"role_key": string,"scope": Json | null,"send_count": number,"status": string,"target": string | null,"team_lead_id": string | null,"token_hash": string,"updated_at": string,"uses": number
                  }
                  ComputedFields: never
                  Insert: {
                    "accepted_at"?: string | null,"accepted_by"?: string | null,"code_hash": string,"created_at"?: string,"created_by": string,"expires_at": string,"id"?: string,"institution_id": string,"language"?: string,"last_sent_at"?: string | null,"max_uses"?: number,"method": string,"name_hint"?: string | null,"role_key": string,"scope"?: Json | null,"send_count"?: number,"status"?: string,"target"?: string | null,"team_lead_id"?: string | null,"token_hash": string,"updated_at"?: string,"uses"?: number
                  }
                  Update: {
                    "accepted_at"?: string | null,"accepted_by"?: string | null,"code_hash"?: string,"created_at"?: string,"created_by"?: string,"expires_at"?: string,"id"?: string,"institution_id"?: string,"language"?: string,"last_sent_at"?: string | null,"max_uses"?: number,"method"?: string,"name_hint"?: string | null,"role_key"?: string,"scope"?: Json | null,"send_count"?: number,"status"?: string,"target"?: string | null,"team_lead_id"?: string | null,"token_hash"?: string,"updated_at"?: string,"uses"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "invitations_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "invitations_institution_id_role_key_fkey"
      columns: ["institution_id","role_key"]
isOneToOne: false
      referencedRelation: "roles"
      referencedColumns: ["institution_id","key"]
    }
                  ]
                },"invite_code_attempts": {
                  Row: {
                    "at": string,"id": number,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "at"?: string,"id"?: never,"user_id": string
                  }
                  Update: {
                    "at"?: string,"id"?: never,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"invoices": {
                  Row: {
                    "buyer": NonNullable<Json>,"coupon_id": string | null,"created_at": string,"created_by": string | null,"discount": number,"due_at": string | null,"id": string,"institution_id": string,"kind": string,"lines": NonNullable<Json>,"number": string,"pack_id": string | null,"paid_at": string | null,"pay_token": string,"period": string,"period_end": string | null,"period_start": string | null,"plan_version_id": string | null,"seller": NonNullable<Json>,"slips": NonNullable<Json>,"status": string,"subtotal": number,"total": number,"vat_amount": number,"vat_rate": number
                  }
                  ComputedFields: never
                  Insert: {
                    "buyer"?: NonNullable<Json>,"coupon_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"discount"?: number,"due_at"?: string | null,"id"?: string,"institution_id": string,"kind"?: string,"lines"?: NonNullable<Json>,"number": string,"pack_id"?: string | null,"paid_at"?: string | null,"pay_token"?: string,"period"?: string,"period_end"?: string | null,"period_start"?: string | null,"plan_version_id"?: string | null,"seller"?: NonNullable<Json>,"slips"?: NonNullable<Json>,"status"?: string,"subtotal"?: number,"total"?: number,"vat_amount"?: number,"vat_rate"?: number
                  }
                  Update: {
                    "buyer"?: NonNullable<Json>,"coupon_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"discount"?: number,"due_at"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"lines"?: NonNullable<Json>,"number"?: string,"pack_id"?: string | null,"paid_at"?: string | null,"pay_token"?: string,"period"?: string,"period_end"?: string | null,"period_start"?: string | null,"plan_version_id"?: string | null,"seller"?: NonNullable<Json>,"slips"?: NonNullable<Json>,"status"?: string,"subtotal"?: number,"total"?: number,"vat_amount"?: number,"vat_rate"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "invoices_coupon_id_fkey"
      columns: ["coupon_id"]
isOneToOne: false
      referencedRelation: "coupons"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "invoices_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "invoices_pack_id_fkey"
      columns: ["pack_id"]
isOneToOne: false
      referencedRelation: "credit_packs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "invoices_plan_version_id_fkey"
      columns: ["plan_version_id"]
isOneToOne: false
      referencedRelation: "plan_versions"
      referencedColumns: ["id"]
    }
                  ]
                },"issued_documents": {
                  Row: {
                    "doc_type": string,"holder_initial": string | null,"id": string,"institution_id": string,"issued_at": string,"issued_by": string | null,"language": string,"lead_id": string | null,"number": string,"payment_id": string | null,"status": string,"template_version": number | null,"test_id": string | null,"verify_token": string,"voided_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "doc_type": string,"holder_initial"?: string | null,"id"?: string,"institution_id": string,"issued_at"?: string,"issued_by"?: string | null,"language"?: string,"lead_id"?: string | null,"number": string,"payment_id"?: string | null,"status"?: string,"template_version"?: number | null,"test_id"?: string | null,"verify_token": string,"voided_at"?: string | null
                  }
                  Update: {
                    "doc_type"?: string,"holder_initial"?: string | null,"id"?: string,"institution_id"?: string,"issued_at"?: string,"issued_by"?: string | null,"language"?: string,"lead_id"?: string | null,"number"?: string,"payment_id"?: string | null,"status"?: string,"template_version"?: number | null,"test_id"?: string | null,"verify_token"?: string,"voided_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "issued_documents_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "issued_documents_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "issued_documents_payment_id_fkey"
      columns: ["payment_id"]
isOneToOne: false
      referencedRelation: "fee_payments"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "issued_documents_test_id_fkey"
      columns: ["test_id"]
isOneToOne: false
      referencedRelation: "admission_tests"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_activity": {
                  Row: {
                    "action": string,"created_at": string,"details": NonNullable<Json>,"id": number,"institution_id": string,"lead_id": string,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"created_at"?: string,"details"?: NonNullable<Json>,"id"?: never,"institution_id": string,"lead_id": string,"user_id"?: string | null
                  }
                  Update: {
                    "action"?: string,"created_at"?: string,"details"?: NonNullable<Json>,"id"?: never,"institution_id"?: string,"lead_id"?: string,"user_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_activity_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_activity_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_bank": {
                  Row: {
                    "area": string | null,"cooldown_until": string | null,"created_at": string,"created_by": string | null,"do_not_call": boolean,"id": string,"institution_id": string,"last_pulled_at": string | null,"last_pulled_by": string | null,"lead_id": string | null,"list_id": string | null,"name": string | null,"note": string | null,"phone": string,"phone_hash": string,"return_reason": string | null,"returned_at": string | null,"returned_by": string | null,"status": string,"tags": (string)[],"times_pulled": number,"updated_at": string,"whatsapp_number": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "area"?: string | null,"cooldown_until"?: string | null,"created_at"?: string,"created_by"?: string | null,"do_not_call"?: boolean,"id"?: string,"institution_id": string,"last_pulled_at"?: string | null,"last_pulled_by"?: string | null,"lead_id"?: string | null,"list_id"?: string | null,"name"?: string | null,"note"?: string | null,"phone": string,"phone_hash": string,"return_reason"?: string | null,"returned_at"?: string | null,"returned_by"?: string | null,"status"?: string,"tags"?: (string)[],"times_pulled"?: number,"updated_at"?: string,"whatsapp_number"?: string | null
                  }
                  Update: {
                    "area"?: string | null,"cooldown_until"?: string | null,"created_at"?: string,"created_by"?: string | null,"do_not_call"?: boolean,"id"?: string,"institution_id"?: string,"last_pulled_at"?: string | null,"last_pulled_by"?: string | null,"lead_id"?: string | null,"list_id"?: string | null,"name"?: string | null,"note"?: string | null,"phone"?: string,"phone_hash"?: string,"return_reason"?: string | null,"returned_at"?: string | null,"returned_by"?: string | null,"status"?: string,"tags"?: (string)[],"times_pulled"?: number,"updated_at"?: string,"whatsapp_number"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_bank_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_bank_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_bank_list_id_fkey"
      columns: ["list_id"]
isOneToOne: false
      referencedRelation: "lead_bank_lists"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_bank_lists": {
                  Row: {
                    "created_at": string,"created_by": string | null,"id": string,"institution_id": string,"name": string,"note": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id": string,"name": string,"note"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id"?: string,"name"?: string,"note"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_bank_lists_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_chance_answers": {
                  Row: {
                    "answer": NonNullable<Json>,"chance": number,"done_at": string,"institution_id": string,"lead_id": string,"level": string,"model": string | null,"provider": string
                  }
                  ComputedFields: never
                  Insert: {
                    "answer"?: NonNullable<Json>,"chance": number,"done_at"?: string,"institution_id": string,"lead_id": string,"level": string,"model"?: string | null,"provider": string
                  }
                  Update: {
                    "answer"?: NonNullable<Json>,"chance"?: number,"done_at"?: string,"institution_id"?: string,"lead_id"?: string,"level"?: string,"model"?: string | null,"provider"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_chance_answers_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_chance_answers_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_chances": {
                  Row: {
                    "actions": NonNullable<Json>,"best_time": string | null,"chance": number | null,"done_at": string | null,"due_at": string | null,"error": string | null,"good": NonNullable<Json>,"institution_id": string,"last_kind": string | null,"lead_id": string,"level": string | null,"level_rank": number | null,"model": string | null,"next_call_days": number | null,"next_call_why": string | null,"objections": NonNullable<Json>,"prev_chance": number | null,"provider": string | null,"queue_kind": string | null,"requested_by": string | null,"risks": NonNullable<Json>,"script": NonNullable<Json>,"side_note": string | null,"stale": boolean,"started_at": string | null,"status": string,"summary": string | null,"tries": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "actions"?: NonNullable<Json>,"best_time"?: string | null,"chance"?: number | null,"done_at"?: string | null,"due_at"?: string | null,"error"?: string | null,"good"?: NonNullable<Json>,"institution_id": string,"last_kind"?: string | null,"lead_id": string,"level"?: string | null,"level_rank"?: never,"model"?: string | null,"next_call_days"?: number | null,"next_call_why"?: string | null,"objections"?: NonNullable<Json>,"prev_chance"?: number | null,"provider"?: string | null,"queue_kind"?: string | null,"requested_by"?: string | null,"risks"?: NonNullable<Json>,"script"?: NonNullable<Json>,"side_note"?: string | null,"stale"?: boolean,"started_at"?: string | null,"status"?: string,"summary"?: string | null,"tries"?: number,"updated_at"?: string
                  }
                  Update: {
                    "actions"?: NonNullable<Json>,"best_time"?: string | null,"chance"?: number | null,"done_at"?: string | null,"due_at"?: string | null,"error"?: string | null,"good"?: NonNullable<Json>,"institution_id"?: string,"last_kind"?: string | null,"lead_id"?: string,"level"?: string | null,"level_rank"?: never,"model"?: string | null,"next_call_days"?: number | null,"next_call_why"?: string | null,"objections"?: NonNullable<Json>,"prev_chance"?: number | null,"provider"?: string | null,"queue_kind"?: string | null,"requested_by"?: string | null,"risks"?: NonNullable<Json>,"script"?: NonNullable<Json>,"side_note"?: string | null,"stale"?: boolean,"started_at"?: string | null,"status"?: string,"summary"?: string | null,"tries"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_chances_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_chances_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: true
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_courses": {
                  Row: {
                    "added_at": string,"course_id": string,"institution_id": string,"lead_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "added_at"?: string,"course_id": string,"institution_id": string,"lead_id": string
                  }
                  Update: {
                    "added_at"?: string,"course_id"?: string,"institution_id"?: string,"lead_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_courses_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_courses_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_courses_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_duplicate_ignores": {
                  Row: {
                    "created_at": string,"created_by": string | null,"institution_id": string,"lead_a": string,"lead_b": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"institution_id": string,"lead_a": string,"lead_b": string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"institution_id"?: string,"lead_a"?: string,"lead_b"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_duplicate_ignores_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_duplicate_ignores_lead_a_fkey"
      columns: ["lead_a"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_duplicate_ignores_lead_b_fkey"
      columns: ["lead_b"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_events": {
                  Row: {
                    "captured_at": string,"captured_by": string | null,"channel": string,"client_id": string | null,"event_id": string,"follow_call": string | null,"follow_sms": string | null,"id": number,"institution_id": string,"is_new": boolean,"lead_id": string,"rating": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "captured_at"?: string,"captured_by"?: string | null,"channel": string,"client_id"?: string | null,"event_id": string,"follow_call"?: string | null,"follow_sms"?: string | null,"id"?: never,"institution_id": string,"is_new": boolean,"lead_id": string,"rating"?: string | null
                  }
                  Update: {
                    "captured_at"?: string,"captured_by"?: string | null,"channel"?: string,"client_id"?: string | null,"event_id"?: string,"follow_call"?: string | null,"follow_sms"?: string | null,"id"?: never,"institution_id"?: string,"is_new"?: boolean,"lead_id"?: string,"rating"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_events_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "events"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_events_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_events_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_external_ids": {
                  Row: {
                    "id": string,"institution_id": string,"key": string,"lead_id": string,"updated_at": string,"updated_by": string | null,"value": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"institution_id": string,"key": string,"lead_id": string,"updated_at"?: string,"updated_by"?: string | null,"value": string
                  }
                  Update: {
                    "id"?: string,"institution_id"?: string,"key"?: string,"lead_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"value"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_external_ids_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_external_ids_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_files": {
                  Row: {
                    "created_at": string,"deleted_at": string | null,"deleted_by": string | null,"drive_account": string | null,"drive_file_id": string | null,"error": string | null,"field_id": string | null,"id": string,"institution_id": string,"lead_id": string,"merged_from": string | null,"mime": string,"name": string,"next_at": string,"paper_id": string | null,"size_bytes": number,"storage_path": string | null,"tries": number,"uploaded_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"deleted_at"?: string | null,"deleted_by"?: string | null,"drive_account"?: string | null,"drive_file_id"?: string | null,"error"?: string | null,"field_id"?: string | null,"id": string,"institution_id": string,"lead_id": string,"merged_from"?: string | null,"mime": string,"name": string,"next_at"?: string,"paper_id"?: string | null,"size_bytes": number,"storage_path"?: string | null,"tries"?: number,"uploaded_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"deleted_at"?: string | null,"deleted_by"?: string | null,"drive_account"?: string | null,"drive_file_id"?: string | null,"error"?: string | null,"field_id"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string,"merged_from"?: string | null,"mime"?: string,"name"?: string,"next_at"?: string,"paper_id"?: string | null,"size_bytes"?: number,"storage_path"?: string | null,"tries"?: number,"uploaded_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_files_field_id_fkey"
      columns: ["field_id"]
isOneToOne: false
      referencedRelation: "custom_field_defs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_files_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_files_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_files_paper_id_fkey"
      columns: ["paper_id"]
isOneToOne: false
      referencedRelation: "admission_papers"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_guardians": {
                  Row: {
                    "created_at": string,"created_by": string | null,"custom": NonNullable<Json>,"id": string,"institution_id": string,"is_primary": boolean,"lead_id": string,"name": string | null,"nid": string | null,"occupation": string | null,"phone": string | null,"relation": string | null,"sort_order": number,"updated_at": string,"whatsapp": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"custom"?: NonNullable<Json>,"id"?: string,"institution_id": string,"is_primary"?: boolean,"lead_id": string,"name"?: string | null,"nid"?: string | null,"occupation"?: string | null,"phone"?: string | null,"relation"?: string | null,"sort_order"?: number,"updated_at"?: string,"whatsapp"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"custom"?: NonNullable<Json>,"id"?: string,"institution_id"?: string,"is_primary"?: boolean,"lead_id"?: string,"name"?: string | null,"nid"?: string | null,"occupation"?: string | null,"phone"?: string | null,"relation"?: string | null,"sort_order"?: number,"updated_at"?: string,"whatsapp"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_guardians_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_guardians_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_handover_tasks": {
                  Row: {
                    "done_at": string | null,"done_by": string | null,"due_at": string | null,"handover_id": string,"id": string,"institution_id": string,"position": number,"reminded_at": string | null,"title": string
                  }
                  ComputedFields: never
                  Insert: {
                    "done_at"?: string | null,"done_by"?: string | null,"due_at"?: string | null,"handover_id": string,"id"?: string,"institution_id": string,"position": number,"reminded_at"?: string | null,"title": string
                  }
                  Update: {
                    "done_at"?: string | null,"done_by"?: string | null,"due_at"?: string | null,"handover_id"?: string,"id"?: string,"institution_id"?: string,"position"?: number,"reminded_at"?: string | null,"title"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_handover_tasks_handover_id_fkey"
      columns: ["handover_id"]
isOneToOne: false
      referencedRelation: "lead_handovers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_handover_tasks_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_handovers": {
                  Row: {
                    "acknowledged_at": string | null,"batch_id": string,"cancel_reason": string | null,"cancelled_at": string | null,"cancelled_by": string | null,"created_at": string,"done_at": string | null,"from_user": string | null,"id": string,"institution_id": string,"lead_id": string,"note": string | null,"seen_at": string | null,"status": string,"to_user": string,"urgent": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "acknowledged_at"?: string | null,"batch_id": string,"cancel_reason"?: string | null,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"created_at"?: string,"done_at"?: string | null,"from_user"?: string | null,"id"?: string,"institution_id": string,"lead_id": string,"note"?: string | null,"seen_at"?: string | null,"status"?: string,"to_user": string,"urgent"?: boolean
                  }
                  Update: {
                    "acknowledged_at"?: string | null,"batch_id"?: string,"cancel_reason"?: string | null,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"created_at"?: string,"done_at"?: string | null,"from_user"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string,"note"?: string | null,"seen_at"?: string | null,"status"?: string,"to_user"?: string,"urgent"?: boolean
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_handovers_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_handovers_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_media": {
                  Row: {
                    "call_id": string | null,"context": string,"created_at": string,"deleted_at": string | null,"deleted_by": string | null,"duration_sec": number,"id": string,"institution_id": string,"kind": string,"lead_id": string,"merged_from": string | null,"mime": string,"segments": Json | null,"size_bytes": number,"storage_path": string,"transcribed_at": string | null,"transcript": string | null,"transcript_error": string | null,"transcript_next": string | null,"transcript_status": string,"transcript_tries": number,"uploaded_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "call_id"?: string | null,"context"?: string,"created_at"?: string,"deleted_at"?: string | null,"deleted_by"?: string | null,"duration_sec": number,"id": string,"institution_id": string,"kind"?: string,"lead_id": string,"merged_from"?: string | null,"mime"?: string,"segments"?: Json | null,"size_bytes": number,"storage_path": string,"transcribed_at"?: string | null,"transcript"?: string | null,"transcript_error"?: string | null,"transcript_next"?: string | null,"transcript_status"?: string,"transcript_tries"?: number,"uploaded_by"?: string | null
                  }
                  Update: {
                    "call_id"?: string | null,"context"?: string,"created_at"?: string,"deleted_at"?: string | null,"deleted_by"?: string | null,"duration_sec"?: number,"id"?: string,"institution_id"?: string,"kind"?: string,"lead_id"?: string,"merged_from"?: string | null,"mime"?: string,"segments"?: Json | null,"size_bytes"?: number,"storage_path"?: string,"transcribed_at"?: string | null,"transcript"?: string | null,"transcript_error"?: string | null,"transcript_next"?: string | null,"transcript_status"?: string,"transcript_tries"?: number,"uploaded_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_media_call_id_fkey"
      columns: ["call_id"]
isOneToOne: false
      referencedRelation: "call_logs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_media_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_media_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_merges": {
                  Row: {
                    "id": string,"institution_id": string,"main_after": NonNullable<Json>,"main_before": NonNullable<Json>,"main_lead_id": string,"merged_at": string,"merged_by": string | null,"moved": NonNullable<Json>,"other_ids": (string)[],"undone_at": string | null,"undone_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"institution_id": string,"main_after": NonNullable<Json>,"main_before": NonNullable<Json>,"main_lead_id": string,"merged_at"?: string,"merged_by"?: string | null,"moved"?: NonNullable<Json>,"other_ids": (string)[],"undone_at"?: string | null,"undone_by"?: string | null
                  }
                  Update: {
                    "id"?: string,"institution_id"?: string,"main_after"?: NonNullable<Json>,"main_before"?: NonNullable<Json>,"main_lead_id"?: string,"merged_at"?: string,"merged_by"?: string | null,"moved"?: NonNullable<Json>,"other_ids"?: (string)[],"undone_at"?: string | null,"undone_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_merges_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_merges_main_lead_id_fkey"
      columns: ["main_lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_negotiations": {
                  Row: {
                    "course_id": string,"final_total": number | null,"id": string,"institution_id": string,"lead_id": string,"list_items": Json | null,"list_total": number | null,"locked_at": string | null,"started_at": string,"started_by": string | null,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "course_id": string,"final_total"?: number | null,"id"?: string,"institution_id": string,"lead_id": string,"list_items"?: Json | null,"list_total"?: number | null,"locked_at"?: string | null,"started_at"?: string,"started_by"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "course_id"?: string,"final_total"?: number | null,"id"?: string,"institution_id"?: string,"lead_id"?: string,"list_items"?: Json | null,"list_total"?: number | null,"locked_at"?: string | null,"started_at"?: string,"started_by"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_negotiations_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_negotiations_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_negotiations_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_paper_files": {
                  Row: {
                    "created_at": string,"id": string,"institution_id": string,"lead_id": string,"mime": string,"name": string,"paper_id": string,"reject_reason": string | null,"reviewed_at": string | null,"reviewed_by": string | null,"size_bytes": number,"status": string,"storage_path": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"institution_id": string,"lead_id": string,"mime": string,"name": string,"paper_id": string,"reject_reason"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"size_bytes": number,"status"?: string,"storage_path": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"institution_id"?: string,"lead_id"?: string,"mime"?: string,"name"?: string,"paper_id"?: string,"reject_reason"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"size_bytes"?: number,"status"?: string,"storage_path"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_paper_files_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_paper_files_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_paper_files_paper_id_fkey"
      columns: ["paper_id"]
isOneToOne: false
      referencedRelation: "admission_papers"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_paper_folders": {
                  Row: {
                    "institution_id": string,"kept_at": string,"lead_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"kept_at": string,"lead_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "institution_id"?: string,"kept_at"?: string,"lead_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_paper_folders_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_paper_folders_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: true
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_papers": {
                  Row: {
                    "copy_type": string,"id": string,"institution_id": string,"kept_at": string | null,"lead_id": string,"note": string | null,"paper_id": string,"received_at": string,"received_by": string | null,"returned_at": string | null,"returned_by": string | null,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "copy_type"?: string,"id"?: string,"institution_id": string,"kept_at"?: string | null,"lead_id": string,"note"?: string | null,"paper_id": string,"received_at"?: string,"received_by"?: string | null,"returned_at"?: string | null,"returned_by"?: string | null,"status": string,"updated_at"?: string
                  }
                  Update: {
                    "copy_type"?: string,"id"?: string,"institution_id"?: string,"kept_at"?: string | null,"lead_id"?: string,"note"?: string | null,"paper_id"?: string,"received_at"?: string,"received_by"?: string | null,"returned_at"?: string | null,"returned_by"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_papers_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_papers_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_papers_paper_id_fkey"
      columns: ["paper_id"]
isOneToOne: false
      referencedRelation: "admission_papers"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_sources": {
                  Row: {
                    "id": string,"institution_id": string,"is_active": boolean,"is_referral": boolean,"key": string | null,"name": string,"name_bn": string | null,"sort_order": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"institution_id": string,"is_active"?: boolean,"is_referral": boolean,"key"?: string | null,"name": string,"name_bn"?: string | null,"sort_order"?: number,"updated_at"?: string
                  }
                  Update: {
                    "id"?: string,"institution_id"?: string,"is_active"?: boolean,"is_referral"?: boolean,"key"?: string | null,"name"?: string,"name_bn"?: string | null,"sort_order"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_sources_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_speed_alerts": {
                  Row: {
                    "institution_id": string,"lead_id": string,"sent_at": string,"step": string
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"lead_id": string,"sent_at"?: string,"step": string
                  }
                  Update: {
                    "institution_id"?: string,"lead_id"?: string,"sent_at"?: string,"step"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_speed_alerts_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_speed_alerts_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_stage_history": {
                  Row: {
                    "changed_at": string,"changed_by": string | null,"from_stage_id": string | null,"id": number,"institution_id": string,"lead_id": string,"note": string | null,"to_stage_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "changed_at"?: string,"changed_by"?: string | null,"from_stage_id"?: string | null,"id"?: never,"institution_id": string,"lead_id": string,"note"?: string | null,"to_stage_id"?: string | null
                  }
                  Update: {
                    "changed_at"?: string,"changed_by"?: string | null,"from_stage_id"?: string | null,"id"?: never,"institution_id"?: string,"lead_id"?: string,"note"?: string | null,"to_stage_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_stage_history_from_stage_id_fkey"
      columns: ["from_stage_id"]
isOneToOne: false
      referencedRelation: "pipeline_stages"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_stage_history_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_stage_history_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_stage_history_to_stage_id_fkey"
      columns: ["to_stage_id"]
isOneToOne: false
      referencedRelation: "pipeline_stages"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_stars": {
                  Row: {
                    "created_at": string,"institution_id": string,"lead_id": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"institution_id": string,"lead_id": string,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"institution_id"?: string,"lead_id"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_stars_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_stars_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_tags": {
                  Row: {
                    "institution_id": string,"lead_id": string,"tag_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"lead_id": string,"tag_id": string
                  }
                  Update: {
                    "institution_id"?: string,"lead_id"?: string,"tag_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_tags_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_tags_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_tags_tag_id_fkey"
      columns: ["tag_id"]
isOneToOne: false
      referencedRelation: "tags"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_types": {
                  Row: {
                    "id": string,"institution_id": string,"is_active": boolean,"name": string,"sort_order": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"institution_id": string,"is_active"?: boolean,"name": string,"sort_order"?: number,"updated_at"?: string
                  }
                  Update: {
                    "id"?: string,"institution_id"?: string,"is_active"?: boolean,"name"?: string,"sort_order"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_types_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_views": {
                  Row: {
                    "institution_id": string,"lead_id": string,"user_id": string,"viewed_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"lead_id": string,"user_id": string,"viewed_at"?: string
                  }
                  Update: {
                    "institution_id"?: string,"lead_id"?: string,"user_id"?: string,"viewed_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_views_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_views_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_visits": {
                  Row: {
                    "created_at": string,"created_by": string | null,"id": string,"institution_id": string,"lead_id": string,"note": string | null,"planned_at": string | null,"reminded_at": string | null,"status": string,"updated_at": string,"updated_by": string | null,"visited_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id": string,"lead_id": string,"note"?: string | null,"planned_at"?: string | null,"reminded_at"?: string | null,"status"?: string,"updated_at"?: string,"updated_by"?: string | null,"visited_at"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string,"note"?: string | null,"planned_at"?: string | null,"reminded_at"?: string | null,"status"?: string,"updated_at"?: string,"updated_by"?: string | null,"visited_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_visits_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_visits_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"lead_workflow_steps": {
                  Row: {
                    "done_at": string,"done_by": string | null,"id": string,"institution_id": string,"lead_id": string,"note": string | null,"step_key": string
                  }
                  ComputedFields: never
                  Insert: {
                    "done_at"?: string,"done_by"?: string | null,"id"?: string,"institution_id": string,"lead_id": string,"note"?: string | null,"step_key": string
                  }
                  Update: {
                    "done_at"?: string,"done_by"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string,"note"?: string | null,"step_key"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lead_workflow_steps_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lead_workflow_steps_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"leads": {
                  Row: {
                    "academic_year_id": string | null,"admission_note": string | null,"admitted_at": string | null,"admitted_batch_id": string | null,"admitted_by": string | null,"admitted_course_id": string | null,"admitted_section_id": string | null,"alt_phone": string | null,"alt_phone_hash": string | null,"alt_phone_intro": string | null,"area": string | null,"assigned_to": string | null,"assignment_method": string | null,"banked_at": string | null,"branch_id": string | null,"call_attempts": number,"campaign_id": string | null,"cancel_note": string | null,"cancel_reason": string | null,"cancelled_at": string | null,"cancelled_by": string | null,"closed_at": string | null,"course_ids": (string)[],"created_at": string,"created_by": string | null,"custom": NonNullable<Json>,"deleted_at": string | null,"deleted_by": string | null,"email": string | null,"event_id": string | null,"extra_phone_hashes": (string)[],"extra_phones": (string)[],"extra_phones_text": string | null,"fee_discount": number | null,"fee_due": number | null,"fee_final": number | null,"fee_full": number | null,"fee_last_paid_at": string | null,"fee_paid": number,"fee_status": string | null,"fee_updated_at": string | null,"guardian_name": string | null,"guardian_phone": string | null,"guardian_phone_intro": string | null,"guardian_relation": string | null,"id": string,"import_batch_id": string | null,"institution_id": string,"is_demo": boolean,"last_contacted_at": string | null,"lead_type_id": string | null,"lost_at": string | null,"lost_by": string | null,"lost_competitor_id": string | null,"lost_competitor_text": string | null,"lost_note": string | null,"lost_reason_id": string | null,"lost_sub_reason_id": string | null,"merged_at": string | null,"merged_into": string | null,"name": string,"next_follow_up_at": string | null,"notes": string | null,"phone": string | null,"phone_hash": string | null,"phone_intro": string | null,"pipeline_course_id": string | null,"preferred_language": string | null,"rating": string | null,"referred_by": string | null,"referred_by_referrer_id": string | null,"request_id": string | null,"score": number | null,"score_at": string | null,"score_reasons": Json | null,"source_id": string | null,"stage_id": string,"student_custom": NonNullable<Json>,"student_ref": string | null,"unreachable_at": string | null,"updated_at": string,"version": number,"visit_at": string | null,"visit_status": string | null,"wf_confirmed_at": string | null,"wf_next": string | null,"wf_next_ready": boolean,"whatsapp_number": string | null,"whatsapp_username": string | null,"workplace": string | null,"workplace_key": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "academic_year_id"?: string | null,"admission_note"?: string | null,"admitted_at"?: string | null,"admitted_batch_id"?: string | null,"admitted_by"?: string | null,"admitted_course_id"?: string | null,"admitted_section_id"?: string | null,"alt_phone"?: string | null,"alt_phone_hash"?: string | null,"alt_phone_intro"?: string | null,"area"?: string | null,"assigned_to"?: string | null,"assignment_method"?: string | null,"banked_at"?: string | null,"branch_id"?: string | null,"call_attempts"?: number,"campaign_id"?: string | null,"cancel_note"?: string | null,"cancel_reason"?: string | null,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"closed_at"?: string | null,"course_ids"?: (string)[],"created_at"?: string,"created_by"?: string | null,"custom"?: NonNullable<Json>,"deleted_at"?: string | null,"deleted_by"?: string | null,"email"?: string | null,"event_id"?: string | null,"extra_phone_hashes"?: (string)[],"extra_phones"?: (string)[],"extra_phones_text"?: string | null,"fee_discount"?: number | null,"fee_due"?: number | null,"fee_final"?: number | null,"fee_full"?: number | null,"fee_last_paid_at"?: string | null,"fee_paid"?: number,"fee_status"?: string | null,"fee_updated_at"?: string | null,"guardian_name"?: string | null,"guardian_phone"?: string | null,"guardian_phone_intro"?: string | null,"guardian_relation"?: string | null,"id"?: string,"import_batch_id"?: string | null,"institution_id": string,"is_demo"?: boolean,"last_contacted_at"?: string | null,"lead_type_id"?: string | null,"lost_at"?: string | null,"lost_by"?: string | null,"lost_competitor_id"?: string | null,"lost_competitor_text"?: string | null,"lost_note"?: string | null,"lost_reason_id"?: string | null,"lost_sub_reason_id"?: string | null,"merged_at"?: string | null,"merged_into"?: string | null,"name": string,"next_follow_up_at"?: string | null,"notes"?: string | null,"phone"?: string | null,"phone_hash"?: string | null,"phone_intro"?: string | null,"pipeline_course_id"?: string | null,"preferred_language"?: string | null,"rating"?: string | null,"referred_by"?: string | null,"referred_by_referrer_id"?: string | null,"request_id"?: string | null,"score"?: number | null,"score_at"?: string | null,"score_reasons"?: Json | null,"source_id"?: string | null,"stage_id": string,"student_custom"?: NonNullable<Json>,"student_ref"?: string | null,"unreachable_at"?: string | null,"updated_at"?: string,"version"?: number,"visit_at"?: string | null,"visit_status"?: string | null,"wf_confirmed_at"?: string | null,"wf_next"?: string | null,"wf_next_ready"?: boolean,"whatsapp_number"?: string | null,"whatsapp_username"?: string | null,"workplace"?: string | null,"workplace_key"?: never
                  }
                  Update: {
                    "academic_year_id"?: string | null,"admission_note"?: string | null,"admitted_at"?: string | null,"admitted_batch_id"?: string | null,"admitted_by"?: string | null,"admitted_course_id"?: string | null,"admitted_section_id"?: string | null,"alt_phone"?: string | null,"alt_phone_hash"?: string | null,"alt_phone_intro"?: string | null,"area"?: string | null,"assigned_to"?: string | null,"assignment_method"?: string | null,"banked_at"?: string | null,"branch_id"?: string | null,"call_attempts"?: number,"campaign_id"?: string | null,"cancel_note"?: string | null,"cancel_reason"?: string | null,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"closed_at"?: string | null,"course_ids"?: (string)[],"created_at"?: string,"created_by"?: string | null,"custom"?: NonNullable<Json>,"deleted_at"?: string | null,"deleted_by"?: string | null,"email"?: string | null,"event_id"?: string | null,"extra_phone_hashes"?: (string)[],"extra_phones"?: (string)[],"extra_phones_text"?: string | null,"fee_discount"?: number | null,"fee_due"?: number | null,"fee_final"?: number | null,"fee_full"?: number | null,"fee_last_paid_at"?: string | null,"fee_paid"?: number,"fee_status"?: string | null,"fee_updated_at"?: string | null,"guardian_name"?: string | null,"guardian_phone"?: string | null,"guardian_phone_intro"?: string | null,"guardian_relation"?: string | null,"id"?: string,"import_batch_id"?: string | null,"institution_id"?: string,"is_demo"?: boolean,"last_contacted_at"?: string | null,"lead_type_id"?: string | null,"lost_at"?: string | null,"lost_by"?: string | null,"lost_competitor_id"?: string | null,"lost_competitor_text"?: string | null,"lost_note"?: string | null,"lost_reason_id"?: string | null,"lost_sub_reason_id"?: string | null,"merged_at"?: string | null,"merged_into"?: string | null,"name"?: string,"next_follow_up_at"?: string | null,"notes"?: string | null,"phone"?: string | null,"phone_hash"?: string | null,"phone_intro"?: string | null,"pipeline_course_id"?: string | null,"preferred_language"?: string | null,"rating"?: string | null,"referred_by"?: string | null,"referred_by_referrer_id"?: string | null,"request_id"?: string | null,"score"?: number | null,"score_at"?: string | null,"score_reasons"?: Json | null,"source_id"?: string | null,"stage_id"?: string,"student_custom"?: NonNullable<Json>,"student_ref"?: string | null,"unreachable_at"?: string | null,"updated_at"?: string,"version"?: number,"visit_at"?: string | null,"visit_status"?: string | null,"wf_confirmed_at"?: string | null,"wf_next"?: string | null,"wf_next_ready"?: boolean,"whatsapp_number"?: string | null,"whatsapp_username"?: string | null,"workplace"?: string | null,"workplace_key"?: never
                  }
                  Relationships: [
                    {
      foreignKeyName: "leads_academic_year_id_fkey"
      columns: ["academic_year_id"]
isOneToOne: false
      referencedRelation: "academic_years"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_admitted_batch_id_fkey"
      columns: ["admitted_batch_id"]
isOneToOne: false
      referencedRelation: "batches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_admitted_course_id_fkey"
      columns: ["admitted_course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_admitted_section_id_fkey"
      columns: ["admitted_section_id"]
isOneToOne: false
      referencedRelation: "batch_sections"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_campaign_id_fkey"
      columns: ["campaign_id"]
isOneToOne: false
      referencedRelation: "campaigns"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "events"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_lead_type_id_fkey"
      columns: ["lead_type_id"]
isOneToOne: false
      referencedRelation: "lead_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_lost_competitor_id_fkey"
      columns: ["lost_competitor_id"]
isOneToOne: false
      referencedRelation: "competitors"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_lost_reason_id_fkey"
      columns: ["lost_reason_id"]
isOneToOne: false
      referencedRelation: "lost_reasons"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_lost_sub_reason_id_fkey"
      columns: ["lost_sub_reason_id"]
isOneToOne: false
      referencedRelation: "lost_reasons"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_merged_into_fkey"
      columns: ["merged_into"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_pipeline_course_id_fkey"
      columns: ["pipeline_course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_referred_by_referrer_id_fkey"
      columns: ["referred_by_referrer_id"]
isOneToOne: false
      referencedRelation: "referrers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_source_id_fkey"
      columns: ["source_id"]
isOneToOne: false
      referencedRelation: "lead_sources"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "leads_stage_id_fkey"
      columns: ["stage_id"]
isOneToOne: false
      referencedRelation: "pipeline_stages"
      referencedColumns: ["id"]
    }
                  ]
                },"legal_acceptances": {
                  Row: {
                    "accepted_at": string,"document": string,"id": number,"target_institution_id": string | null,"user_id": string,"version": string
                  }
                  ComputedFields: never
                  Insert: {
                    "accepted_at"?: string,"document": string,"id"?: never,"target_institution_id"?: string | null,"user_id": string,"version": string
                  }
                  Update: {
                    "accepted_at"?: string,"document"?: string,"id"?: never,"target_institution_id"?: string | null,"user_id"?: string,"version"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "legal_acceptances_target_institution_id_fkey"
      columns: ["target_institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"login_otps": {
                  Row: {
                    "code_hash": string | null,"expires_at": string,"id": number,"ip": string,"phone": string,"sent_at": string,"tries": number,"used_at": string | null,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "code_hash"?: string | null,"expires_at": string,"id"?: never,"ip"?: string,"phone": string,"sent_at"?: string,"tries"?: number,"used_at"?: string | null,"user_id"?: string | null
                  }
                  Update: {
                    "code_hash"?: string | null,"expires_at"?: string,"id"?: never,"ip"?: string,"phone"?: string,"sent_at"?: string,"tries"?: number,"used_at"?: string | null,"user_id"?: string | null
                  }
                  Relationships: [
                    
                  ]
                },"lost_reasons": {
                  Row: {
                    "asks_competitor": boolean,"course_ids": (string)[],"group_key": string,"id": string,"institution_id": string,"is_active": boolean,"name": string,"name_bn": string | null,"note_required": boolean,"parent_id": string | null,"sort_order": number,"suggest_revive_months": number | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "asks_competitor"?: boolean,"course_ids"?: (string)[],"group_key"?: string,"id"?: string,"institution_id": string,"is_active"?: boolean,"name": string,"name_bn"?: string | null,"note_required"?: boolean,"parent_id"?: string | null,"sort_order"?: number,"suggest_revive_months"?: number | null,"updated_at"?: string
                  }
                  Update: {
                    "asks_competitor"?: boolean,"course_ids"?: (string)[],"group_key"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"name"?: string,"name_bn"?: string | null,"note_required"?: boolean,"parent_id"?: string | null,"sort_order"?: number,"suggest_revive_months"?: number | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lost_reasons_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lost_reasons_parent_id_fkey"
      columns: ["parent_id"]
isOneToOne: false
      referencedRelation: "lost_reasons"
      referencedColumns: ["id"]
    }
                  ]
                },"lotteries": {
                  Row: {
                    "academic_year_id": string | null,"closed_at": string | null,"confirm_by": string | null,"confirm_hours": number,"course_id": string,"created_at": string,"created_by": string | null,"id": string,"institution_id": string,"name": string,"public_token": string | null,"published_at": string | null,"published_by": string | null,"quotas": NonNullable<Json>,"seats": number,"source": string,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "academic_year_id"?: string | null,"closed_at"?: string | null,"confirm_by"?: string | null,"confirm_hours"?: number,"course_id": string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id": string,"name": string,"public_token"?: string | null,"published_at"?: string | null,"published_by"?: string | null,"quotas"?: NonNullable<Json>,"seats": number,"source"?: string,"status"?: string
                  }
                  Update: {
                    "academic_year_id"?: string | null,"closed_at"?: string | null,"confirm_by"?: string | null,"confirm_hours"?: number,"course_id"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id"?: string,"name"?: string,"public_token"?: string | null,"published_at"?: string | null,"published_by"?: string | null,"quotas"?: NonNullable<Json>,"seats"?: number,"source"?: string,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "lotteries_academic_year_id_fkey"
      columns: ["academic_year_id"]
isOneToOne: false
      referencedRelation: "academic_years"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lotteries_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lotteries_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"lottery_draws": {
                  Row: {
                    "algorithm": string,"drawn_at": string,"drawn_by": string | null,"entries_hash": string,"id": string,"institution_id": string,"lottery_id": string,"reason": string | null,"result": NonNullable<Json>,"seed": string,"superseded_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "algorithm": string,"drawn_at"?: string,"drawn_by"?: string | null,"entries_hash": string,"id"?: string,"institution_id": string,"lottery_id": string,"reason"?: string | null,"result": NonNullable<Json>,"seed": string,"superseded_at"?: string | null
                  }
                  Update: {
                    "algorithm"?: string,"drawn_at"?: string,"drawn_by"?: string | null,"entries_hash"?: string,"id"?: string,"institution_id"?: string,"lottery_id"?: string,"reason"?: string | null,"result"?: NonNullable<Json>,"seed"?: string,"superseded_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lottery_draws_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lottery_draws_lottery_id_fkey"
      columns: ["lottery_id"]
isOneToOne: false
      referencedRelation: "lotteries"
      referencedColumns: ["id"]
    }
                  ]
                },"lottery_entries": {
                  Row: {
                    "added_at": string,"added_by": string | null,"confirm_by": string | null,"decided_at": string | null,"draw_position": number | null,"id": string,"institution_id": string,"lead_id": string,"lottery_id": string,"quota": string | null,"result": string,"serial": string,"wait_no": number | null,"won_quota": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "added_at"?: string,"added_by"?: string | null,"confirm_by"?: string | null,"decided_at"?: string | null,"draw_position"?: number | null,"id"?: string,"institution_id": string,"lead_id": string,"lottery_id": string,"quota"?: string | null,"result"?: string,"serial": string,"wait_no"?: number | null,"won_quota"?: string | null
                  }
                  Update: {
                    "added_at"?: string,"added_by"?: string | null,"confirm_by"?: string | null,"decided_at"?: string | null,"draw_position"?: number | null,"id"?: string,"institution_id"?: string,"lead_id"?: string,"lottery_id"?: string,"quota"?: string | null,"result"?: string,"serial"?: string,"wait_no"?: number | null,"won_quota"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "lottery_entries_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lottery_entries_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "lottery_entries_lottery_id_fkey"
      columns: ["lottery_id"]
isOneToOne: false
      referencedRelation: "lotteries"
      referencedColumns: ["id"]
    }
                  ]
                },"memberships": {
                  Row: {
                    "call_sync_required": boolean,"created_at": string,"deactivated_at": string | null,"deactivated_by": string | null,"id": string,"institution_id": string,"invited_by": string | null,"joined_at": string | null,"leaderboard_hidden": boolean,"request_note": string | null,"requested_at": string | null,"role_key": string,"scope": Json | null,"status": string,"team_lead_id": string | null,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "call_sync_required"?: boolean,"created_at"?: string,"deactivated_at"?: string | null,"deactivated_by"?: string | null,"id"?: string,"institution_id": string,"invited_by"?: string | null,"joined_at"?: string | null,"leaderboard_hidden"?: boolean,"request_note"?: string | null,"requested_at"?: string | null,"role_key": string,"scope"?: Json | null,"status"?: string,"team_lead_id"?: string | null,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "call_sync_required"?: boolean,"created_at"?: string,"deactivated_at"?: string | null,"deactivated_by"?: string | null,"id"?: string,"institution_id"?: string,"invited_by"?: string | null,"joined_at"?: string | null,"leaderboard_hidden"?: boolean,"request_note"?: string | null,"requested_at"?: string | null,"role_key"?: string,"scope"?: Json | null,"status"?: string,"team_lead_id"?: string | null,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "memberships_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "memberships_institution_id_role_key_fkey"
      columns: ["institution_id","role_key"]
isOneToOne: false
      referencedRelation: "roles"
      referencedColumns: ["institution_id","key"]
    }
                  ]
                },"merit_lists": {
                  Row: {
                    "cut_off": number | null,"id": string,"institution_id": string,"is_current": boolean,"list": NonNullable<Json>,"offer_until": string | null,"published_at": string,"published_by": string | null,"reason": string | null,"seats": number,"test_id": string,"waitlist": number
                  }
                  ComputedFields: never
                  Insert: {
                    "cut_off"?: number | null,"id"?: string,"institution_id": string,"is_current"?: boolean,"list": NonNullable<Json>,"offer_until"?: string | null,"published_at"?: string,"published_by"?: string | null,"reason"?: string | null,"seats": number,"test_id": string,"waitlist"?: number
                  }
                  Update: {
                    "cut_off"?: number | null,"id"?: string,"institution_id"?: string,"is_current"?: boolean,"list"?: NonNullable<Json>,"offer_until"?: string | null,"published_at"?: string,"published_by"?: string | null,"reason"?: string | null,"seats"?: number,"test_id"?: string,"waitlist"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "merit_lists_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "merit_lists_test_id_fkey"
      columns: ["test_id"]
isOneToOne: false
      referencedRelation: "admission_tests"
      referencedColumns: ["id"]
    }
                  ]
                },"message_ledger": {
                  Row: {
                    "channel": string,"class": string,"contact_point_id": string,"created_at": string,"id": number,"institution_id": string,"purpose": string | null,"send_at": string,"source": string,"source_ref": string | null,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "channel": string,"class": string,"contact_point_id": string,"created_at"?: string,"id"?: never,"institution_id": string,"purpose"?: string | null,"send_at": string,"source": string,"source_ref"?: string | null,"status"?: string
                  }
                  Update: {
                    "channel"?: string,"class"?: string,"contact_point_id"?: string,"created_at"?: string,"id"?: never,"institution_id"?: string,"purpose"?: string | null,"send_at"?: string,"source"?: string,"source_ref"?: string | null,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "message_ledger_contact_point_id_fkey"
      columns: ["contact_point_id"]
isOneToOne: false
      referencedRelation: "contact_points"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "message_ledger_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"message_templates": {
                  Row: {
                    "body": string,"category": string,"channels": (string)[],"course_ids": (string)[],"created_at": string,"id": string,"institution_id": string,"is_active": boolean,"is_shared": boolean,"lang": string,"last_used_at": string | null,"name": string,"owner_id": string | null,"sort_order": number,"subject": string | null,"updated_at": string,"use_count": number,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "body": string,"category"?: string,"channels"?: (string)[],"course_ids"?: (string)[],"created_at"?: string,"id"?: string,"institution_id": string,"is_active"?: boolean,"is_shared"?: boolean,"lang"?: string,"last_used_at"?: string | null,"name": string,"owner_id"?: string | null,"sort_order"?: number,"subject"?: string | null,"updated_at"?: string,"use_count"?: number,"version"?: number
                  }
                  Update: {
                    "body"?: string,"category"?: string,"channels"?: (string)[],"course_ids"?: (string)[],"created_at"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"is_shared"?: boolean,"lang"?: string,"last_used_at"?: string | null,"name"?: string,"owner_id"?: string | null,"sort_order"?: number,"subject"?: string | null,"updated_at"?: string,"use_count"?: number,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "message_templates_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"mfa_codes": {
                  Row: {
                    "code_hash": string,"expires_at": string,"id": number,"method": string,"sent_at": string,"sent_to": string,"session_id": string,"used_at": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code_hash": string,"expires_at": string,"id"?: never,"method": string,"sent_at"?: string,"sent_to": string,"session_id": string,"used_at"?: string | null,"user_id": string
                  }
                  Update: {
                    "code_hash"?: string,"expires_at"?: string,"id"?: never,"method"?: string,"sent_at"?: string,"sent_to"?: string,"session_id"?: string,"used_at"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"mfa_recovery_codes": {
                  Row: {
                    "code_hash": string,"created_at": string,"used_at": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code_hash": string,"created_at"?: string,"used_at"?: string | null,"user_id": string
                  }
                  Update: {
                    "code_hash"?: string,"created_at"?: string,"used_at"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"mfa_session_grants": {
                  Row: {
                    "method": string,"session_id": string,"user_id": string,"verified_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "method": string,"session_id": string,"user_id": string,"verified_at"?: string
                  }
                  Update: {
                    "method"?: string,"session_id"?: string,"user_id"?: string,"verified_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"modules": {
                  Row: {
                    "default_on": boolean,"depends_on": (string)[],"in_use": boolean,"is_core": boolean,"key": string,"name_bn": string,"name_en": string,"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "default_on"?: boolean,"depends_on"?: (string)[],"in_use"?: boolean,"is_core"?: boolean,"key": string,"name_bn": string,"name_en": string,"sort"?: number
                  }
                  Update: {
                    "default_on"?: boolean,"depends_on"?: (string)[],"in_use"?: boolean,"is_core"?: boolean,"key"?: string,"name_bn"?: string,"name_en"?: string,"sort"?: number
                  }
                  Relationships: [
                    
                  ]
                },"negotiation_events": {
                  Row: {
                    "amount": number | null,"created_at": string,"created_by": string | null,"id": string,"institution_id": string,"kind": string,"lead_id": string,"negotiation_id": string,"note": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount"?: number | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id": string,"kind": string,"lead_id": string,"negotiation_id": string,"note"?: string | null
                  }
                  Update: {
                    "amount"?: number | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"lead_id"?: string,"negotiation_id"?: string,"note"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "negotiation_events_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "negotiation_events_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "negotiation_events_negotiation_id_fkey"
      columns: ["negotiation_id"]
isOneToOne: false
      referencedRelation: "lead_negotiations"
      referencedColumns: ["id"]
    }
                  ]
                },"note_insights": {
                  Row: {
                    "created_at": string,"id": string,"institution_id": string,"interest": number | null,"job_id": string | null,"lead_id": string,"note_at": string,"objections": (string)[],"promise_on": string | null,"promise_text": string | null,"quality": string | null,"read_at": string | null,"source": string,"source_id": string,"status": string,"text_hash": string,"tip": string | null,"tries": number,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"institution_id": string,"interest"?: number | null,"job_id"?: string | null,"lead_id": string,"note_at": string,"objections"?: (string)[],"promise_on"?: string | null,"promise_text"?: string | null,"quality"?: string | null,"read_at"?: string | null,"source": string,"source_id": string,"status"?: string,"text_hash": string,"tip"?: string | null,"tries"?: number,"user_id"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"institution_id"?: string,"interest"?: number | null,"job_id"?: string | null,"lead_id"?: string,"note_at"?: string,"objections"?: (string)[],"promise_on"?: string | null,"promise_text"?: string | null,"quality"?: string | null,"read_at"?: string | null,"source"?: string,"source_id"?: string,"status"?: string,"text_hash"?: string,"tip"?: string | null,"tries"?: number,"user_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "note_insights_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "note_insights_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"notification_kinds": {
                  Row: {
                    "group_key": string,"in_use": boolean,"key": string,"module_key": string | null,"sort": number,"switchable": boolean,"title_bn": string,"title_en": string
                  }
                  ComputedFields: never
                  Insert: {
                    "group_key": string,"in_use"?: boolean,"key": string,"module_key"?: string | null,"sort": number,"switchable"?: boolean,"title_bn": string,"title_en": string
                  }
                  Update: {
                    "group_key"?: string,"in_use"?: boolean,"key"?: string,"module_key"?: string | null,"sort"?: number,"switchable"?: boolean,"title_bn"?: string,"title_en"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "notification_kinds_module_key_fkey"
      columns: ["module_key"]
isOneToOne: false
      referencedRelation: "modules"
      referencedColumns: ["key"]
    }
                  ]
                },"notification_prefs": {
                  Row: {
                    "institution_id": string,"muted": (string)[],"quiet_end": string | null,"quiet_start": string | null,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"muted"?: (string)[],"quiet_end"?: string | null,"quiet_start"?: string | null,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "institution_id"?: string,"muted"?: (string)[],"quiet_end"?: string | null,"quiet_start"?: string | null,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "notification_prefs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"notifications": {
                  Row: {
                    "body": string,"claimed_at": string | null,"created_at": string,"data": NonNullable<Json>,"dedupe": string | null,"deliver_after": string,"delivered_at": string | null,"fcm_message_id": string | null,"id": string,"institution_id": string,"kind": string,"push_attempts": number,"push_status": string,"read_at": string | null,"sent_at": string | null,"title": string,"urgent": boolean,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "body"?: string,"claimed_at"?: string | null,"created_at"?: string,"data"?: NonNullable<Json>,"dedupe"?: string | null,"deliver_after"?: string,"delivered_at"?: string | null,"fcm_message_id"?: string | null,"id"?: string,"institution_id": string,"kind": string,"push_attempts"?: number,"push_status"?: string,"read_at"?: string | null,"sent_at"?: string | null,"title": string,"urgent"?: boolean,"user_id": string
                  }
                  Update: {
                    "body"?: string,"claimed_at"?: string | null,"created_at"?: string,"data"?: NonNullable<Json>,"dedupe"?: string | null,"deliver_after"?: string,"delivered_at"?: string | null,"fcm_message_id"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"push_attempts"?: number,"push_status"?: string,"read_at"?: string | null,"sent_at"?: string | null,"title"?: string,"urgent"?: boolean,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "notifications_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "notifications_kind_fkey"
      columns: ["kind"]
isOneToOne: false
      referencedRelation: "notification_kinds"
      referencedColumns: ["key"]
    }
                  ]
                },"number_counters": {
                  Row: {
                    "institution_id": string,"last_value": number,"pattern_id": string,"scope_key": string
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"last_value"?: number,"pattern_id": string,"scope_key": string
                  }
                  Update: {
                    "institution_id"?: string,"last_value"?: number,"pattern_id"?: string,"scope_key"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "number_counters_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "number_counters_pattern_id_fkey"
      columns: ["pattern_id"]
isOneToOne: false
      referencedRelation: "number_patterns"
      referencedColumns: ["id"]
    }
                  ]
                },"number_patterns": {
                  Row: {
                    "doc_type": string,"id": string,"institution_id": string,"pattern": string,"reserved": NonNullable<Json>,"scope": string,"start_value": number,"updated_at": string,"updated_by": string | null,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "doc_type": string,"id"?: string,"institution_id": string,"pattern": string,"reserved"?: NonNullable<Json>,"scope"?: string,"start_value"?: number,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
                  }
                  Update: {
                    "doc_type"?: string,"id"?: string,"institution_id"?: string,"pattern"?: string,"reserved"?: NonNullable<Json>,"scope"?: string,"start_value"?: number,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "number_patterns_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"offer_answers": {
                  Row: {
                    "answer": string,"answered_at": string,"id": string,"institution_id": string,"lead_id": string,"merit_list_id": string | null,"phone_used": string | null,"reason": string | null,"terms": Json | null,"test_id": string,"typed_name": string | null,"user_agent": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "answer": string,"answered_at"?: string,"id"?: string,"institution_id": string,"lead_id": string,"merit_list_id"?: string | null,"phone_used"?: string | null,"reason"?: string | null,"terms"?: Json | null,"test_id": string,"typed_name"?: string | null,"user_agent"?: string | null
                  }
                  Update: {
                    "answer"?: string,"answered_at"?: string,"id"?: string,"institution_id"?: string,"lead_id"?: string,"merit_list_id"?: string | null,"phone_used"?: string | null,"reason"?: string | null,"terms"?: Json | null,"test_id"?: string,"typed_name"?: string | null,"user_agent"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "offer_answers_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "offer_answers_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "offer_answers_merit_list_id_fkey"
      columns: ["merit_list_id"]
isOneToOne: false
      referencedRelation: "merit_lists"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "offer_answers_test_id_fkey"
      columns: ["test_id"]
isOneToOne: false
      referencedRelation: "admission_tests"
      referencedColumns: ["id"]
    }
                  ]
                },"onboarding_progress": {
                  Row: {
                    "data": NonNullable<Json>,"institution_id": string,"status": string,"step_key": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "data"?: NonNullable<Json>,"institution_id": string,"status"?: string,"step_key": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "data"?: NonNullable<Json>,"institution_id"?: string,"status"?: string,"step_key"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "onboarding_progress_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"password_history": {
                  Row: {
                    "hash": string,"id": number,"replaced_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "hash": string,"id"?: never,"replaced_at"?: string,"user_id": string
                  }
                  Update: {
                    "hash"?: string,"id"?: never,"replaced_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"payment_attempts": {
                  Row: {
                    "amount": number,"created_at": string,"finished_at": string | null,"gateway": string,"id": string,"institution_id": string,"link_id": string,"live": boolean,"reason": string | null,"ref": string,"status": string,"txn": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"created_at"?: string,"finished_at"?: string | null,"gateway": string,"id"?: string,"institution_id": string,"link_id": string,"live": boolean,"reason"?: string | null,"ref": string,"status"?: string,"txn"?: string | null
                  }
                  Update: {
                    "amount"?: number,"created_at"?: string,"finished_at"?: string | null,"gateway"?: string,"id"?: string,"institution_id"?: string,"link_id"?: string,"live"?: boolean,"reason"?: string | null,"ref"?: string,"status"?: string,"txn"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "payment_attempts_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payment_attempts_link_id_fkey"
      columns: ["link_id"]
isOneToOne: false
      referencedRelation: "payment_links"
      referencedColumns: ["id"]
    }
                  ]
                },"payment_links": {
                  Row: {
                    "amount": number,"cancelled_at": string | null,"cancelled_by": string | null,"course_id": string | null,"created_at": string,"created_by": string | null,"expires_at": string,"gateway": string | null,"gateway_txn": string | null,"head": string,"id": string,"institution_id": string,"lead_id": string,"paid_amount": number | null,"paid_at": string | null,"payment_id": string | null,"status": string,"token": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"course_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"expires_at": string,"gateway"?: string | null,"gateway_txn"?: string | null,"head": string,"id"?: string,"institution_id": string,"lead_id": string,"paid_amount"?: number | null,"paid_at"?: string | null,"payment_id"?: string | null,"status"?: string,"token": string
                  }
                  Update: {
                    "amount"?: number,"cancelled_at"?: string | null,"cancelled_by"?: string | null,"course_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"expires_at"?: string,"gateway"?: string | null,"gateway_txn"?: string | null,"head"?: string,"id"?: string,"institution_id"?: string,"lead_id"?: string,"paid_amount"?: number | null,"paid_at"?: string | null,"payment_id"?: string | null,"status"?: string,"token"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "payment_links_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payment_links_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payment_links_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "payment_links_payment_id_fkey"
      columns: ["payment_id"]
isOneToOne: false
      referencedRelation: "fee_payments"
      referencedColumns: ["id"]
    }
                  ]
                },"permissions": {
                  Row: {
                    "group_key": string,"in_use": boolean,"key": string,"label_bn": string,"label_en": string,"owner_only": boolean,"platform_only": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "group_key": string,"in_use"?: boolean,"key": string,"label_bn": string,"label_en": string,"owner_only"?: boolean,"platform_only"?: boolean
                  }
                  Update: {
                    "group_key"?: string,"in_use"?: boolean,"key"?: string,"label_bn"?: string,"label_en"?: string,"owner_only"?: boolean,"platform_only"?: boolean
                  }
                  Relationships: [
                    
                  ]
                },"pipeline_stages": {
                  Row: {
                    "ask_date": boolean,"color": string | null,"counts_as_interested": boolean,"counts_as_ready": boolean,"course_ids": (string)[] | null,"date_label": string | null,"follow_up_days": number | null,"id": string,"institution_id": string,"is_active": boolean,"is_system": boolean,"key": string,"kind": string,"name": string,"name_bn": string | null,"note_required": boolean,"requirements": NonNullable<Json>,"sort_order": number,"stale_days": number | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "ask_date"?: boolean,"color"?: string | null,"counts_as_interested": boolean,"counts_as_ready": boolean,"course_ids"?: (string)[] | null,"date_label"?: string | null,"follow_up_days"?: number | null,"id"?: string,"institution_id": string,"is_active"?: boolean,"is_system"?: boolean,"key": string,"kind"?: string,"name": string,"name_bn"?: string | null,"note_required"?: boolean,"requirements"?: NonNullable<Json>,"sort_order"?: number,"stale_days"?: number | null,"updated_at"?: string
                  }
                  Update: {
                    "ask_date"?: boolean,"color"?: string | null,"counts_as_interested"?: boolean,"counts_as_ready"?: boolean,"course_ids"?: (string)[] | null,"date_label"?: string | null,"follow_up_days"?: number | null,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"is_system"?: boolean,"key"?: string,"kind"?: string,"name"?: string,"name_bn"?: string | null,"note_required"?: boolean,"requirements"?: NonNullable<Json>,"sort_order"?: number,"stale_days"?: number | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "pipeline_stages_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"plan_limit_notices": {
                  Row: {
                    "institution_id": string,"level": number,"meter": string,"month": string,"sent_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"level": number,"meter": string,"month": string,"sent_at"?: string
                  }
                  Update: {
                    "institution_id"?: string,"level"?: number,"meter"?: string,"month"?: string,"sent_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "plan_limit_notices_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"plan_versions": {
                  Row: {
                    "created_by": string | null,"id": string,"included_credits": NonNullable<Json>,"limits": NonNullable<Json>,"modules": (string)[] | null,"plan_id": string,"price_monthly_bdt": number | null,"price_yearly_bdt": number | null,"valid_from": string,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_by"?: string | null,"id"?: string,"included_credits"?: NonNullable<Json>,"limits"?: NonNullable<Json>,"modules"?: (string)[] | null,"plan_id": string,"price_monthly_bdt"?: number | null,"price_yearly_bdt"?: number | null,"valid_from"?: string,"version": number
                  }
                  Update: {
                    "created_by"?: string | null,"id"?: string,"included_credits"?: NonNullable<Json>,"limits"?: NonNullable<Json>,"modules"?: (string)[] | null,"plan_id"?: string,"price_monthly_bdt"?: number | null,"price_yearly_bdt"?: number | null,"valid_from"?: string,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "plan_versions_plan_id_fkey"
      columns: ["plan_id"]
isOneToOne: false
      referencedRelation: "plans"
      referencedColumns: ["id"]
    }
                  ]
                },"plans": {
                  Row: {
                    "id": string,"key": string,"name_bn": string,"name_en": string,"public": boolean,"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"key": string,"name_bn": string,"name_en": string,"public"?: boolean,"sort"?: number
                  }
                  Update: {
                    "id"?: string,"key"?: string,"name_bn"?: string,"name_en"?: string,"public"?: boolean,"sort"?: number
                  }
                  Relationships: [
                    
                  ]
                },"platform_admins": {
                  Row: {
                    "created_at": string,"full_name": string | null,"role": string,"support_email": boolean,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"full_name"?: string | null,"role"?: string,"support_email"?: boolean,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"full_name"?: string | null,"role"?: string,"support_email"?: boolean,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"platform_audit": {
                  Row: {
                    "action": string,"actor_id": string | null,"after": Json | null,"at": string,"before": Json | null,"id": number,"reason": string | null,"target_institution_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"actor_id"?: string | null,"after"?: Json | null,"at"?: string,"before"?: Json | null,"id"?: never,"reason"?: string | null,"target_institution_id"?: string | null
                  }
                  Update: {
                    "action"?: string,"actor_id"?: string | null,"after"?: Json | null,"at"?: string,"before"?: Json | null,"id"?: never,"reason"?: string | null,"target_institution_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "platform_audit_target_institution_id_fkey"
      columns: ["target_institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"platform_config": {
                  Row: {
                    "key": string,"updated_at": string,"updated_by": string | null,"value": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "key": string,"updated_at"?: string,"updated_by"?: string | null,"value": NonNullable<Json>
                  }
                  Update: {
                    "key"?: string,"updated_at"?: string,"updated_by"?: string | null,"value"?: NonNullable<Json>
                  }
                  Relationships: [
                    
                  ]
                },"platform_daily_stats": {
                  Row: {
                    "admissions": number,"ai_cost_usd": number,"ai_runs": number,"by_status": NonNullable<Json>,"collected": number,"day": string,"institutions": number,"invoices_paid": number,"leads": number,"made_at": string,"mrr": number,"new_institutions": number,"paying": number,"refunded": number,"sms_sent": number,"staff_active": number
                  }
                  ComputedFields: never
                  Insert: {
                    "admissions"?: number,"ai_cost_usd"?: number,"ai_runs"?: number,"by_status"?: NonNullable<Json>,"collected"?: number,"day": string,"institutions"?: number,"invoices_paid"?: number,"leads"?: number,"made_at"?: string,"mrr"?: number,"new_institutions"?: number,"paying"?: number,"refunded"?: number,"sms_sent"?: number,"staff_active"?: number
                  }
                  Update: {
                    "admissions"?: number,"ai_cost_usd"?: number,"ai_runs"?: number,"by_status"?: NonNullable<Json>,"collected"?: number,"day"?: string,"institutions"?: number,"invoices_paid"?: number,"leads"?: number,"made_at"?: string,"mrr"?: number,"new_institutions"?: number,"paying"?: number,"refunded"?: number,"sms_sent"?: number,"staff_active"?: number
                  }
                  Relationships: [
                    
                  ]
                },"platform_delete_requests": {
                  Row: {
                    "certificate_id": string | null,"decided_at": string | null,"decided_by": string | null,"decision_note": string | null,"expires_at": string,"id": string,"reason": string,"requested_at": string,"requested_by": string | null,"status": string,"target_institution_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "certificate_id"?: string | null,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"expires_at"?: string,"id"?: string,"reason": string,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"target_institution_id": string
                  }
                  Update: {
                    "certificate_id"?: string | null,"decided_at"?: string | null,"decided_by"?: string | null,"decision_note"?: string | null,"expires_at"?: string,"id"?: string,"reason"?: string,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"target_institution_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "platform_delete_requests_target_institution_id_fkey"
      columns: ["target_institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"platform_notes": {
                  Row: {
                    "body": string,"created_at": string,"created_by": string | null,"id": string,"target_institution_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "body": string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"target_institution_id": string
                  }
                  Update: {
                    "body"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"target_institution_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "platform_notes_target_institution_id_fkey"
      columns: ["target_institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"platform_packs": {
                  Row: {
                    "created_at": string,"created_by": string | null,"id": string,"json": NonNullable<Json>,"name": string,"note": string | null,"source_institution": string | null,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"json": NonNullable<Json>,"name": string,"note"?: string | null,"source_institution"?: string | null,"version"?: number
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"id"?: string,"json"?: NonNullable<Json>,"name"?: string,"note"?: string | null,"source_institution"?: string | null,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "platform_packs_source_institution_fkey"
      columns: ["source_institution"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"practice_progress": {
                  Row: {
                    "done_at": string,"institution_id": string,"task": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "done_at"?: string,"institution_id": string,"task": string,"user_id": string
                  }
                  Update: {
                    "done_at"?: string,"institution_id"?: string,"task"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "practice_progress_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"profiles": {
                  Row: {
                    "avatar_url": string | null,"created_at": string,"date_style": string | null,"deleted_at": string | null,"digits": string | null,"email": string | null,"full_name": string | null,"id": string,"last_institution_id": string | null,"list_design": string,"must_change_password": boolean,"password_changed_at": string | null,"phone": string | null,"ui_language": string | null,"updated_at": string,"whatsapp_number": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "avatar_url"?: string | null,"created_at"?: string,"date_style"?: string | null,"deleted_at"?: string | null,"digits"?: string | null,"email"?: string | null,"full_name"?: string | null,"id": string,"last_institution_id"?: string | null,"list_design"?: string,"must_change_password"?: boolean,"password_changed_at"?: string | null,"phone"?: string | null,"ui_language"?: string | null,"updated_at"?: string,"whatsapp_number"?: string | null
                  }
                  Update: {
                    "avatar_url"?: string | null,"created_at"?: string,"date_style"?: string | null,"deleted_at"?: string | null,"digits"?: string | null,"email"?: string | null,"full_name"?: string | null,"id"?: string,"last_institution_id"?: string | null,"list_design"?: string,"must_change_password"?: boolean,"password_changed_at"?: string | null,"phone"?: string | null,"ui_language"?: string | null,"updated_at"?: string,"whatsapp_number"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "profiles_last_institution_id_fkey"
      columns: ["last_institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"public_form_entries": {
                  Row: {
                    "created_at": string,"device_hash": string | null,"fields": NonNullable<Json>,"form_key": string,"id": string,"institution_id": string,"lead_id": string | null,"phone_norm": string | null,"reasons": (string)[],"reviewed_at": string | null,"reviewed_by": string | null,"score": number,"status": string,"verified_phone_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"device_hash"?: string | null,"fields": NonNullable<Json>,"form_key": string,"id"?: string,"institution_id": string,"lead_id"?: string | null,"phone_norm"?: string | null,"reasons"?: (string)[],"reviewed_at"?: string | null,"reviewed_by"?: string | null,"score"?: number,"status": string,"verified_phone_at"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"device_hash"?: string | null,"fields"?: NonNullable<Json>,"form_key"?: string,"id"?: string,"institution_id"?: string,"lead_id"?: string | null,"phone_norm"?: string | null,"reasons"?: (string)[],"reviewed_at"?: string | null,"reviewed_by"?: string | null,"score"?: number,"status"?: string,"verified_phone_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "public_form_entries_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"public_form_hits": {
                  Row: {
                    "at": string,"form_key": string,"id": number,"institution_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "at"?: string,"form_key": string,"id"?: never,"institution_id": string
                  }
                  Update: {
                    "at"?: string,"form_key"?: string,"id"?: never,"institution_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "public_form_hits_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"push_devices": {
                  Row: {
                    "app_version": string | null,"channel_on": boolean,"checked_at": string,"device_id": string,"device_label": string | null,"has_token": boolean,"last_institution_id": string | null,"permission": string,"platform": string,"token_error": string | null,"user_id": string,"version_code": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "app_version"?: string | null,"channel_on"?: boolean,"checked_at"?: string,"device_id": string,"device_label"?: string | null,"has_token"?: boolean,"last_institution_id"?: string | null,"permission"?: string,"platform"?: string,"token_error"?: string | null,"user_id": string,"version_code"?: number | null
                  }
                  Update: {
                    "app_version"?: string | null,"channel_on"?: boolean,"checked_at"?: string,"device_id"?: string,"device_label"?: string | null,"has_token"?: boolean,"last_institution_id"?: string | null,"permission"?: string,"platform"?: string,"token_error"?: string | null,"user_id"?: string,"version_code"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "push_devices_last_institution_id_fkey"
      columns: ["last_institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"push_tokens": {
                  Row: {
                    "device_id": string,"errors": number,"last_error": string | null,"last_error_at": string | null,"last_ok_at": string | null,"platform": string,"token": string,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "device_id": string,"errors"?: number,"last_error"?: string | null,"last_error_at"?: string | null,"last_ok_at"?: string | null,"platform"?: string,"token": string,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "device_id"?: string,"errors"?: number,"last_error"?: string | null,"last_error_at"?: string | null,"last_ok_at"?: string | null,"platform"?: string,"token"?: string,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"receipt_counters": {
                  Row: {
                    "institution_id": string,"kind": string,"last": number,"year": number
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"kind": string,"last"?: number,"year": number
                  }
                  Update: {
                    "institution_id"?: string,"kind"?: string,"last"?: number,"year"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "receipt_counters_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"referral_link_opens": {
                  Row: {
                    "code": string,"day": string,"institution_id": string,"last_at": string,"opens": number,"referrer_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"day": string,"institution_id": string,"last_at"?: string,"opens"?: number,"referrer_id": string
                  }
                  Update: {
                    "code"?: string,"day"?: string,"institution_id"?: string,"last_at"?: string,"opens"?: number,"referrer_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "referral_link_opens_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referral_link_opens_referrer_id_fkey"
      columns: ["referrer_id"]
isOneToOne: false
      referencedRelation: "referrers"
      referencedColumns: ["id"]
    }
                  ]
                },"referral_links": {
                  Row: {
                    "code": string,"course_ids": (string)[],"created_at": string,"created_by": string | null,"hide_name": boolean,"institution_id": string,"referrer_id": string,"show_info": boolean,"was_main": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"course_ids"?: (string)[],"created_at"?: string,"created_by"?: string | null,"hide_name"?: boolean,"institution_id": string,"referrer_id": string,"show_info"?: boolean,"was_main"?: boolean
                  }
                  Update: {
                    "code"?: string,"course_ids"?: (string)[],"created_at"?: string,"created_by"?: string | null,"hide_name"?: boolean,"institution_id"?: string,"referrer_id"?: string,"show_info"?: boolean,"was_main"?: boolean
                  }
                  Relationships: [
                    {
      foreignKeyName: "referral_links_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referral_links_referrer_id_fkey"
      columns: ["referrer_id"]
isOneToOne: false
      referencedRelation: "referrers"
      referencedColumns: ["id"]
    }
                  ]
                },"referral_rewards": {
                  Row: {
                    "amount": number,"course_id": string | null,"created_at": string,"flagged": string | null,"id": string,"institution_id": string,"kind": string,"lead_id": string | null,"method": string | null,"note": string | null,"paid_at": string | null,"paid_by": string | null,"referrer_id": string,"status": string,"tier_at": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount": number,"course_id"?: string | null,"created_at"?: string,"flagged"?: string | null,"id"?: string,"institution_id": string,"kind": string,"lead_id"?: string | null,"method"?: string | null,"note"?: string | null,"paid_at"?: string | null,"paid_by"?: string | null,"referrer_id": string,"status"?: string,"tier_at"?: number | null
                  }
                  Update: {
                    "amount"?: number,"course_id"?: string | null,"created_at"?: string,"flagged"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"lead_id"?: string | null,"method"?: string | null,"note"?: string | null,"paid_at"?: string | null,"paid_by"?: string | null,"referrer_id"?: string,"status"?: string,"tier_at"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "referral_rewards_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referral_rewards_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referral_rewards_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referral_rewards_referrer_id_fkey"
      columns: ["referrer_id"]
isOneToOne: false
      referencedRelation: "referrers"
      referencedColumns: ["id"]
    }
                  ]
                },"referrals": {
                  Row: {
                    "area": string | null,"channel": string,"course_id": string | null,"created_at": string,"created_by": string | null,"handled_at": string | null,"handled_by": string | null,"id": string,"institution_id": string,"lead_id": string | null,"link_code": string | null,"link_courses": (string)[],"name": string,"note": string | null,"phone": string,"referrer_id": string,"reject_reason": string | null,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "area"?: string | null,"channel"?: string,"course_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"handled_at"?: string | null,"handled_by"?: string | null,"id"?: string,"institution_id": string,"lead_id"?: string | null,"link_code"?: string | null,"link_courses"?: (string)[],"name": string,"note"?: string | null,"phone": string,"referrer_id": string,"reject_reason"?: string | null,"status"?: string
                  }
                  Update: {
                    "area"?: string | null,"channel"?: string,"course_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"handled_at"?: string | null,"handled_by"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string | null,"link_code"?: string | null,"link_courses"?: (string)[],"name"?: string,"note"?: string | null,"phone"?: string,"referrer_id"?: string,"reject_reason"?: string | null,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "referrals_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referrals_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referrals_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referrals_referrer_id_fkey"
      columns: ["referrer_id"]
isOneToOne: false
      referencedRelation: "referrers"
      referencedColumns: ["id"]
    }
                  ]
                },"referrer_events": {
                  Row: {
                    "body": string | null,"by_user": string | null,"data": NonNullable<Json>,"happened_at": string,"id": number,"institution_id": string,"kind": string,"referrer_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "body"?: string | null,"by_user"?: string | null,"data"?: NonNullable<Json>,"happened_at"?: string,"id"?: never,"institution_id": string,"kind": string,"referrer_id": string
                  }
                  Update: {
                    "body"?: string | null,"by_user"?: string | null,"data"?: NonNullable<Json>,"happened_at"?: string,"id"?: never,"institution_id"?: string,"kind"?: string,"referrer_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "referrer_events_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referrer_events_referrer_id_fkey"
      columns: ["referrer_id"]
isOneToOne: false
      referencedRelation: "referrers"
      referencedColumns: ["id"]
    }
                  ]
                },"referrers": {
                  Row: {
                    "course_id": string | null,"course_name_old": string | null,"created_at": string,"created_by": string | null,"custom": NonNullable<Json>,"deleted_at": string | null,"deleted_by": string | null,"email": string | null,"id": string,"institution_id": string,"lead_id": string | null,"name": string,"notes": string | null,"passing_year": number | null,"phone": string | null,"ref_code": string,"session": string | null,"student_ref": string | null,"updated_at": string,"whatsapp": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "course_id"?: string | null,"course_name_old"?: string | null,"created_at"?: string,"created_by"?: string | null,"custom"?: NonNullable<Json>,"deleted_at"?: string | null,"deleted_by"?: string | null,"email"?: string | null,"id"?: string,"institution_id": string,"lead_id"?: string | null,"name": string,"notes"?: string | null,"passing_year"?: number | null,"phone"?: string | null,"ref_code": string,"session"?: string | null,"student_ref"?: string | null,"updated_at"?: string,"whatsapp"?: string | null
                  }
                  Update: {
                    "course_id"?: string | null,"course_name_old"?: string | null,"created_at"?: string,"created_by"?: string | null,"custom"?: NonNullable<Json>,"deleted_at"?: string | null,"deleted_by"?: string | null,"email"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string | null,"name"?: string,"notes"?: string | null,"passing_year"?: number | null,"phone"?: string | null,"ref_code"?: string,"session"?: string | null,"student_ref"?: string | null,"updated_at"?: string,"whatsapp"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "referrers_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referrers_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "referrers_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"report_schedules": {
                  Row: {
                    "active": boolean,"by_email": boolean,"created_at": string,"files": (string)[],"frequency": string,"hour": number,"id": string,"institution_id": string,"last_key": string | null,"last_sent_at": string | null,"month_day": number | null,"owner_id": string,"recipients": (string)[],"report_id": string,"weekday": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"by_email"?: boolean,"created_at"?: string,"files"?: (string)[],"frequency": string,"hour": number,"id"?: string,"institution_id": string,"last_key"?: string | null,"last_sent_at"?: string | null,"month_day"?: number | null,"owner_id": string,"recipients": (string)[],"report_id": string,"weekday"?: number | null
                  }
                  Update: {
                    "active"?: boolean,"by_email"?: boolean,"created_at"?: string,"files"?: (string)[],"frequency"?: string,"hour"?: number,"id"?: string,"institution_id"?: string,"last_key"?: string | null,"last_sent_at"?: string | null,"month_day"?: number | null,"owner_id"?: string,"recipients"?: (string)[],"report_id"?: string,"weekday"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "report_schedules_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "report_schedules_report_id_fkey"
      columns: ["report_id"]
isOneToOne: false
      referencedRelation: "saved_reports"
      referencedColumns: ["id"]
    }
                  ]
                },"roles": {
                  Row: {
                    "acts_as": string,"created_at": string,"description": string | null,"id": string,"institution_id": string,"is_system": boolean,"key": string,"name_bn": string,"name_en": string,"permissions": (string)[],"rank": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "acts_as"?: string,"created_at"?: string,"description"?: string | null,"id"?: string,"institution_id": string,"is_system"?: boolean,"key": string,"name_bn": string,"name_en": string,"permissions"?: (string)[],"rank"?: number,"updated_at"?: string
                  }
                  Update: {
                    "acts_as"?: string,"created_at"?: string,"description"?: string | null,"id"?: string,"institution_id"?: string,"is_system"?: boolean,"key"?: string,"name_bn"?: string,"name_en"?: string,"permissions"?: (string)[],"rank"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "roles_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"rule_queue": {
                  Row: {
                    "created_at": string,"dedupe_key": string,"depth": number,"event": NonNullable<Json>,"id": number,"institution_id": string,"lead_id": string,"rule_id": string,"rule_version": number | null,"run_after": string,"status": string,"step": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"dedupe_key": string,"depth"?: number,"event"?: NonNullable<Json>,"id"?: never,"institution_id": string,"lead_id": string,"rule_id": string,"rule_version"?: number | null,"run_after"?: string,"status"?: string,"step"?: number
                  }
                  Update: {
                    "created_at"?: string,"dedupe_key"?: string,"depth"?: number,"event"?: NonNullable<Json>,"id"?: never,"institution_id"?: string,"lead_id"?: string,"rule_id"?: string,"rule_version"?: number | null,"run_after"?: string,"status"?: string,"step"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "rule_queue_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "rule_queue_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "rule_queue_rule_id_fkey"
      columns: ["rule_id"]
isOneToOne: false
      referencedRelation: "rules"
      referencedColumns: ["id"]
    }
                  ]
                },"rule_runs": {
                  Row: {
                    "depth": number,"id": number,"institution_id": string,"lead_id": string | null,"ran_at": string,"reason": string | null,"rule_id": string,"rule_version": number,"status": string,"steps": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "depth"?: number,"id"?: never,"institution_id": string,"lead_id"?: string | null,"ran_at"?: string,"reason"?: string | null,"rule_id": string,"rule_version": number,"status": string,"steps"?: NonNullable<Json>
                  }
                  Update: {
                    "depth"?: number,"id"?: never,"institution_id"?: string,"lead_id"?: string | null,"ran_at"?: string,"reason"?: string | null,"rule_id"?: string,"rule_version"?: number,"status"?: string,"steps"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "rule_runs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "rule_runs_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "rule_runs_rule_id_fkey"
      columns: ["rule_id"]
isOneToOne: false
      referencedRelation: "rules"
      referencedColumns: ["id"]
    }
                  ]
                },"rule_versions": {
                  Row: {
                    "def": NonNullable<Json>,"institution_id": string,"rule_id": string,"saved_at": string,"saved_by": string | null,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "def": NonNullable<Json>,"institution_id": string,"rule_id": string,"saved_at"?: string,"saved_by"?: string | null,"version": number
                  }
                  Update: {
                    "def"?: NonNullable<Json>,"institution_id"?: string,"rule_id"?: string,"saved_at"?: string,"saved_by"?: string | null,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "rule_versions_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "rule_versions_rule_id_fkey"
      columns: ["rule_id"]
isOneToOne: false
      referencedRelation: "rules"
      referencedColumns: ["id"]
    }
                  ]
                },"rules": {
                  Row: {
                    "actions": NonNullable<Json>,"conditions": NonNullable<Json>,"created_at": string,"created_by": string | null,"fail_streak": number,"id": string,"institution_id": string,"last_error": string | null,"last_run_at": string | null,"limits": NonNullable<Json>,"msg_count": number,"msg_day": string | null,"name": string,"rr_index": number,"starter_key": string | null,"status": string,"trigger": NonNullable<Json>,"trigger_type": string | null,"updated_at": string,"updated_by": string | null,"version": number
                  }
                  ComputedFields: never
                  Insert: {
                    "actions"?: NonNullable<Json>,"conditions"?: NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"fail_streak"?: number,"id"?: string,"institution_id": string,"last_error"?: string | null,"last_run_at"?: string | null,"limits"?: NonNullable<Json>,"msg_count"?: number,"msg_day"?: string | null,"name": string,"rr_index"?: number,"starter_key"?: string | null,"status"?: string,"trigger": NonNullable<Json>,"trigger_type"?: never,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
                  }
                  Update: {
                    "actions"?: NonNullable<Json>,"conditions"?: NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"fail_streak"?: number,"id"?: string,"institution_id"?: string,"last_error"?: string | null,"last_run_at"?: string | null,"limits"?: NonNullable<Json>,"msg_count"?: number,"msg_day"?: string | null,"name"?: string,"rr_index"?: number,"starter_key"?: string | null,"status"?: string,"trigger"?: NonNullable<Json>,"trigger_type"?: never,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "rules_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"saved_filters": {
                  Row: {
                    "created_at": string,"filters": NonNullable<Json>,"group_by": string | null,"id": string,"institution_id": string,"is_shared": boolean,"list_key": string,"name": string,"owner_id": string,"role_keys": (string)[] | null,"sort": string | null,"sort_order": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"filters": NonNullable<Json>,"group_by"?: string | null,"id"?: string,"institution_id": string,"is_shared"?: boolean,"list_key"?: string,"name": string,"owner_id": string,"role_keys"?: (string)[] | null,"sort"?: string | null,"sort_order"?: number
                  }
                  Update: {
                    "created_at"?: string,"filters"?: NonNullable<Json>,"group_by"?: string | null,"id"?: string,"institution_id"?: string,"is_shared"?: boolean,"list_key"?: string,"name"?: string,"owner_id"?: string,"role_keys"?: (string)[] | null,"sort"?: string | null,"sort_order"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "saved_filters_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"saved_reports": {
                  Row: {
                    "config": NonNullable<Json>,"created_at": string,"id": string,"institution_id": string,"kind": string,"name": string,"owner_id": string,"shared": boolean,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "config": NonNullable<Json>,"created_at"?: string,"id"?: string,"institution_id": string,"kind"?: string,"name": string,"owner_id": string,"shared"?: boolean,"updated_at"?: string
                  }
                  Update: {
                    "config"?: NonNullable<Json>,"created_at"?: string,"id"?: string,"institution_id"?: string,"kind"?: string,"name"?: string,"owner_id"?: string,"shared"?: boolean,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "saved_reports_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"self_forms": {
                  Row: {
                    "draft": NonNullable<Json>,"institution_id": string,"lead_id": string,"reopened_at": string | null,"reopened_by": string | null,"saved_at": string | null,"submitted_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "draft"?: NonNullable<Json>,"institution_id": string,"lead_id": string,"reopened_at"?: string | null,"reopened_by"?: string | null,"saved_at"?: string | null,"submitted_at"?: string | null
                  }
                  Update: {
                    "draft"?: NonNullable<Json>,"institution_id"?: string,"lead_id"?: string,"reopened_at"?: string | null,"reopened_by"?: string | null,"saved_at"?: string | null,"submitted_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "self_forms_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "self_forms_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: true
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"self_service_links": {
                  Row: {
                    "created_at": string,"created_by": string | null,"expires_at": string,"for_phone": string | null,"id": string,"institution_id": string,"last_opened_at": string | null,"lead_id": string,"opens": number,"otp_locked_until": string | null,"revoke_reason": string | null,"revoked_at": string | null,"revoked_by": string | null,"token_hash": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"expires_at": string,"for_phone"?: string | null,"id"?: string,"institution_id": string,"last_opened_at"?: string | null,"lead_id": string,"opens"?: number,"otp_locked_until"?: string | null,"revoke_reason"?: string | null,"revoked_at"?: string | null,"revoked_by"?: string | null,"token_hash": string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"expires_at"?: string,"for_phone"?: string | null,"id"?: string,"institution_id"?: string,"last_opened_at"?: string | null,"lead_id"?: string,"opens"?: number,"otp_locked_until"?: string | null,"revoke_reason"?: string | null,"revoked_at"?: string | null,"revoked_by"?: string | null,"token_hash"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "self_service_links_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "self_service_links_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"self_service_otps": {
                  Row: {
                    "code_hash": string,"expires_at": string,"id": string,"institution_id": string,"link_id": string,"sent_at": string,"sent_to": string,"tries": number,"used_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "code_hash": string,"expires_at": string,"id"?: string,"institution_id": string,"link_id": string,"sent_at"?: string,"sent_to": string,"tries"?: number,"used_at"?: string | null
                  }
                  Update: {
                    "code_hash"?: string,"expires_at"?: string,"id"?: string,"institution_id"?: string,"link_id"?: string,"sent_at"?: string,"sent_to"?: string,"tries"?: number,"used_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "self_service_otps_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "self_service_otps_link_id_fkey"
      columns: ["link_id"]
isOneToOne: false
      referencedRelation: "self_service_links"
      referencedColumns: ["id"]
    }
                  ]
                },"self_service_sessions": {
                  Row: {
                    "ended_at": string | null,"expires_at": string,"id": string,"institution_id": string,"link_id": string,"otp_verified_at": string,"phone_used": string | null,"session_hash": string,"user_agent": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "ended_at"?: string | null,"expires_at": string,"id"?: string,"institution_id": string,"link_id": string,"otp_verified_at"?: string,"phone_used"?: string | null,"session_hash": string,"user_agent"?: string | null
                  }
                  Update: {
                    "ended_at"?: string | null,"expires_at"?: string,"id"?: string,"institution_id"?: string,"link_id"?: string,"otp_verified_at"?: string,"phone_used"?: string | null,"session_hash"?: string,"user_agent"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "self_service_sessions_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "self_service_sessions_link_id_fkey"
      columns: ["link_id"]
isOneToOne: false
      referencedRelation: "self_service_links"
      referencedColumns: ["id"]
    }
                  ]
                },"send_suppressions": {
                  Row: {
                    "channel": string,"contact_point_id": string,"created_at": string,"id": number,"institution_id": string,"reason": string,"source": string,"source_ref": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "channel": string,"contact_point_id": string,"created_at"?: string,"id"?: never,"institution_id": string,"reason": string,"source": string,"source_ref"?: string | null
                  }
                  Update: {
                    "channel"?: string,"contact_point_id"?: string,"created_at"?: string,"id"?: never,"institution_id"?: string,"reason"?: string,"source"?: string,"source_ref"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "send_suppressions_contact_point_id_fkey"
      columns: ["contact_point_id"]
isOneToOne: false
      referencedRelation: "contact_points"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "send_suppressions_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"session_context": {
                  Row: {
                    "entered_at": string,"institution_id": string,"session_id": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "entered_at"?: string,"institution_id": string,"session_id": string,"user_id": string
                  }
                  Update: {
                    "entered_at"?: string,"institution_id"?: string,"session_id"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "session_context_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"setting_definitions": {
                  Row: {
                    "created_at": string,"default_value": NonNullable<Json>,"description": string,"key": string,"schema": NonNullable<Json>,"write_permission": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"default_value": NonNullable<Json>,"description": string,"key": string,"schema": NonNullable<Json>,"write_permission"?: string
                  }
                  Update: {
                    "created_at"?: string,"default_value"?: NonNullable<Json>,"description"?: string,"key"?: string,"schema"?: NonNullable<Json>,"write_permission"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "setting_definitions_write_permission_fkey"
      columns: ["write_permission"]
isOneToOne: false
      referencedRelation: "permissions"
      referencedColumns: ["key"]
    }
                  ]
                },"sms_ai_jobs": {
                  Row: {
                    "ask": NonNullable<Json>,"created_at": string,"done_at": string | null,"drafts": NonNullable<Json>,"error": string | null,"id": string,"institution_id": string,"plan": NonNullable<Json>,"started_at": string | null,"status": string,"tries": number,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "ask": NonNullable<Json>,"created_at"?: string,"done_at"?: string | null,"drafts"?: NonNullable<Json>,"error"?: string | null,"id"?: string,"institution_id": string,"plan"?: NonNullable<Json>,"started_at"?: string | null,"status"?: string,"tries"?: number,"user_id": string
                  }
                  Update: {
                    "ask"?: NonNullable<Json>,"created_at"?: string,"done_at"?: string | null,"drafts"?: NonNullable<Json>,"error"?: string | null,"id"?: string,"institution_id"?: string,"plan"?: NonNullable<Json>,"started_at"?: string | null,"status"?: string,"tries"?: number,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "sms_ai_jobs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"sms_balance_cache": {
                  Row: {
                    "asked_at": string | null,"balance": number | null,"institution_id": string,"raw": string | null,"read_at": string | null,"request_id": number | null,"warned_on": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "asked_at"?: string | null,"balance"?: number | null,"institution_id": string,"raw"?: string | null,"read_at"?: string | null,"request_id"?: number | null,"warned_on"?: string | null
                  }
                  Update: {
                    "asked_at"?: string | null,"balance"?: number | null,"institution_id"?: string,"raw"?: string | null,"read_at"?: string | null,"request_id"?: number | null,"warned_on"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "sms_balance_cache_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: true
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"sms_batches": {
                  Row: {
                    "audience": string,"created_at": string,"created_by": string | null,"done_at": string | null,"event_id": string | null,"filter_label": string | null,"group_key": string | null,"id": string,"institution_id": string,"message": string,"name": string | null,"provider_id": string | null,"rule_id": string | null,"scheduled_at": string | null,"sender_kind": string,"sender_ref": string | null,"sender_text": string,"status": string,"total": number
                  }
                  ComputedFields: never
                  Insert: {
                    "audience": string,"created_at"?: string,"created_by"?: string | null,"done_at"?: string | null,"event_id"?: string | null,"filter_label"?: string | null,"group_key"?: string | null,"id"?: string,"institution_id": string,"message": string,"name"?: string | null,"provider_id"?: string | null,"rule_id"?: string | null,"scheduled_at"?: string | null,"sender_kind": string,"sender_ref"?: string | null,"sender_text": string,"status"?: string,"total"?: number
                  }
                  Update: {
                    "audience"?: string,"created_at"?: string,"created_by"?: string | null,"done_at"?: string | null,"event_id"?: string | null,"filter_label"?: string | null,"group_key"?: string | null,"id"?: string,"institution_id"?: string,"message"?: string,"name"?: string | null,"provider_id"?: string | null,"rule_id"?: string | null,"scheduled_at"?: string | null,"sender_kind"?: string,"sender_ref"?: string | null,"sender_text"?: string,"status"?: string,"total"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "sms_batches_event_id_fkey"
      columns: ["event_id"]
isOneToOne: false
      referencedRelation: "events"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sms_batches_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sms_batches_provider_id_fkey"
      columns: ["provider_id"]
isOneToOne: false
      referencedRelation: "sms_providers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sms_batches_rule_id_fkey"
      columns: ["rule_id"]
isOneToOne: false
      referencedRelation: "rules"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sms_batches_sender_ref_fkey"
      columns: ["sender_ref"]
isOneToOne: false
      referencedRelation: "sms_senders"
      referencedColumns: ["id"]
    }
                  ]
                },"sms_messages": {
                  Row: {
                    "batch_id": string,"body": string,"created_at": string,"credits": number,"delivered_at": string | null,"delivery": string | null,"delivery_note": string | null,"done_at": string | null,"error": string | null,"http_status": number | null,"id": number,"institution_id": string,"lead_id": string | null,"ledger_id": number | null,"name": string | null,"not_before": string | null,"parts": number,"phone": string,"provider_ref": string | null,"request_id": number | null,"response": string | null,"sent_at": string | null,"status": string,"tries": number,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "batch_id": string,"body": string,"created_at"?: string,"credits"?: number,"delivered_at"?: string | null,"delivery"?: string | null,"delivery_note"?: string | null,"done_at"?: string | null,"error"?: string | null,"http_status"?: number | null,"id"?: never,"institution_id": string,"lead_id"?: string | null,"ledger_id"?: number | null,"name"?: string | null,"not_before"?: string | null,"parts"?: number,"phone": string,"provider_ref"?: string | null,"request_id"?: number | null,"response"?: string | null,"sent_at"?: string | null,"status"?: string,"tries"?: number,"user_id"?: string | null
                  }
                  Update: {
                    "batch_id"?: string,"body"?: string,"created_at"?: string,"credits"?: number,"delivered_at"?: string | null,"delivery"?: string | null,"delivery_note"?: string | null,"done_at"?: string | null,"error"?: string | null,"http_status"?: number | null,"id"?: never,"institution_id"?: string,"lead_id"?: string | null,"ledger_id"?: number | null,"name"?: string | null,"not_before"?: string | null,"parts"?: number,"phone"?: string,"provider_ref"?: string | null,"request_id"?: number | null,"response"?: string | null,"sent_at"?: string | null,"status"?: string,"tries"?: number,"user_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "sms_messages_batch_id_fkey"
      columns: ["batch_id"]
isOneToOne: false
      referencedRelation: "sms_batches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sms_messages_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sms_messages_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sms_messages_ledger_id_fkey"
      columns: ["ledger_id"]
isOneToOne: false
      referencedRelation: "message_ledger"
      referencedColumns: ["id"]
    }
                  ]
                },"sms_providers": {
                  Row: {
                    "balance_url": string | null,"created_at": string,"id": string,"institution_id": string,"is_active": boolean,"is_platform": boolean,"key_hint": string | null,"method": string,"name": string,"number_format": string,"send_url": string,"success_match": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "balance_url"?: string | null,"created_at"?: string,"id"?: string,"institution_id": string,"is_active"?: boolean,"is_platform"?: boolean,"key_hint"?: string | null,"method"?: string,"name": string,"number_format"?: string,"send_url": string,"success_match"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "balance_url"?: string | null,"created_at"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"is_platform"?: boolean,"key_hint"?: string | null,"method"?: string,"name"?: string,"number_format"?: string,"send_url"?: string,"success_match"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "sms_providers_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"sms_senders": {
                  Row: {
                    "created_at": string,"id": string,"institution_id": string,"is_active": boolean,"is_default": boolean,"kind": string,"label": string | null,"provider_id": string,"sender_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"institution_id": string,"is_active"?: boolean,"is_default"?: boolean,"kind"?: string,"label"?: string | null,"provider_id": string,"sender_id": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"is_default"?: boolean,"kind"?: string,"label"?: string | null,"provider_id"?: string,"sender_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "sms_senders_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "sms_senders_provider_id_fkey"
      columns: ["provider_id"]
isOneToOne: false
      referencedRelation: "sms_providers"
      referencedColumns: ["id"]
    }
                  ]
                },"student_id_rules": {
                  Row: {
                    "batch_id": string | null,"course_id": string | null,"id": string,"institution_id": string,"kind": string,"pattern": string | null,"range_end": number | null,"range_start": number | null,"section_id": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "batch_id"?: string | null,"course_id"?: string | null,"id"?: string,"institution_id": string,"kind": string,"pattern"?: string | null,"range_end"?: number | null,"range_start"?: number | null,"section_id"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "batch_id"?: string | null,"course_id"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"pattern"?: string | null,"range_end"?: number | null,"range_start"?: number | null,"section_id"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "student_id_rules_batch_id_fkey"
      columns: ["batch_id"]
isOneToOne: false
      referencedRelation: "batches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "student_id_rules_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "student_id_rules_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "student_id_rules_section_id_fkey"
      columns: ["section_id"]
isOneToOne: false
      referencedRelation: "batch_sections"
      referencedColumns: ["id"]
    }
                  ]
                },"subscriptions": {
                  Row: {
                    "auto_renew": boolean,"changed_at": string,"changed_by": string | null,"institution_id": string,"next_at": string | null,"next_period": string | null,"next_plan_version_id": string | null,"period": string,"plan_version_id": string,"renews_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "auto_renew"?: boolean,"changed_at"?: string,"changed_by"?: string | null,"institution_id": string,"next_at"?: string | null,"next_period"?: string | null,"next_plan_version_id"?: string | null,"period"?: string,"plan_version_id": string,"renews_at"?: string | null
                  }
                  Update: {
                    "auto_renew"?: boolean,"changed_at"?: string,"changed_by"?: string | null,"institution_id"?: string,"next_at"?: string | null,"next_period"?: string | null,"next_plan_version_id"?: string | null,"period"?: string,"plan_version_id"?: string,"renews_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "subscriptions_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: true
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "subscriptions_next_plan_version_id_fkey"
      columns: ["next_plan_version_id"]
isOneToOne: false
      referencedRelation: "plan_versions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "subscriptions_plan_version_id_fkey"
      columns: ["plan_version_id"]
isOneToOne: false
      referencedRelation: "plan_versions"
      referencedColumns: ["id"]
    }
                  ]
                },"supervisor_ai_jobs": {
                  Row: {
                    "ask_id": string | null,"created_at": string,"done_at": string | null,"due_at": string,"error": string | null,"id": string,"institution_id": string,"kind": string,"period": string | null,"reader": string | null,"requested_by": string | null,"started_at": string | null,"status": string,"subject": string | null,"tries": number
                  }
                  ComputedFields: never
                  Insert: {
                    "ask_id"?: string | null,"created_at"?: string,"done_at"?: string | null,"due_at"?: string,"error"?: string | null,"id"?: string,"institution_id": string,"kind": string,"period"?: string | null,"reader"?: string | null,"requested_by"?: string | null,"started_at"?: string | null,"status"?: string,"subject"?: string | null,"tries"?: number
                  }
                  Update: {
                    "ask_id"?: string | null,"created_at"?: string,"done_at"?: string | null,"due_at"?: string,"error"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"period"?: string | null,"reader"?: string | null,"requested_by"?: string | null,"started_at"?: string | null,"status"?: string,"subject"?: string | null,"tries"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "supervisor_ai_jobs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"supervisor_ai_uses": {
                  Row: {
                    "day": string,"institution_id": string,"kind": string,"n": number,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "day": string,"institution_id": string,"kind": string,"n"?: number,"user_id": string
                  }
                  Update: {
                    "day"?: string,"institution_id"?: string,"kind"?: string,"n"?: number,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "supervisor_ai_uses_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"supervisor_asks": {
                  Row: {
                    "answer": Json | null,"created_at": string,"done_at": string | null,"error": string | null,"id": string,"institution_id": string,"model": string | null,"provider": string | null,"question": string,"status": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "answer"?: Json | null,"created_at"?: string,"done_at"?: string | null,"error"?: string | null,"id"?: string,"institution_id": string,"model"?: string | null,"provider"?: string | null,"question": string,"status"?: string,"user_id": string
                  }
                  Update: {
                    "answer"?: Json | null,"created_at"?: string,"done_at"?: string | null,"error"?: string | null,"id"?: string,"institution_id"?: string,"model"?: string | null,"provider"?: string | null,"question"?: string,"status"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "supervisor_asks_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"supervisor_chat_messages": {
                  Row: {
                    "body": string,"chat_id": string,"created_at": string,"data": NonNullable<Json>,"error": string | null,"id": string,"institution_id": string,"model": string | null,"provider": string | null,"role": string,"started_at": string | null,"status": string,"tries": number
                  }
                  ComputedFields: never
                  Insert: {
                    "body"?: string,"chat_id": string,"created_at"?: string,"data"?: NonNullable<Json>,"error"?: string | null,"id"?: string,"institution_id": string,"model"?: string | null,"provider"?: string | null,"role": string,"started_at"?: string | null,"status"?: string,"tries"?: number
                  }
                  Update: {
                    "body"?: string,"chat_id"?: string,"created_at"?: string,"data"?: NonNullable<Json>,"error"?: string | null,"id"?: string,"institution_id"?: string,"model"?: string | null,"provider"?: string | null,"role"?: string,"started_at"?: string | null,"status"?: string,"tries"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "supervisor_chat_messages_chat_id_fkey"
      columns: ["chat_id"]
isOneToOne: false
      referencedRelation: "supervisor_chats"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "supervisor_chat_messages_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"supervisor_chats": {
                  Row: {
                    "created_at": string,"id": string,"institution_id": string,"memory": string | null,"pinned": boolean,"title": string,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"institution_id": string,"memory"?: string | null,"pinned"?: boolean,"title"?: string,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"institution_id"?: string,"memory"?: string | null,"pinned"?: boolean,"title"?: string,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "supervisor_chats_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"supervisor_findings": {
                  Row: {
                    "audience": string,"closed_at": string | null,"created_at": string,"day": string | null,"id": string,"info": NonNullable<Json>,"institution_id": string,"key": string,"lead_id": string | null,"lead_ids": (string)[],"marked_at": string | null,"marked_by": string | null,"rule": string,"severity": string,"snooze_until": string | null,"status": string,"updated_at": string,"user_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "audience": string,"closed_at"?: string | null,"created_at"?: string,"day"?: string | null,"id"?: string,"info"?: NonNullable<Json>,"institution_id": string,"key": string,"lead_id"?: string | null,"lead_ids"?: (string)[],"marked_at"?: string | null,"marked_by"?: string | null,"rule": string,"severity": string,"snooze_until"?: string | null,"status"?: string,"updated_at"?: string,"user_id"?: string | null
                  }
                  Update: {
                    "audience"?: string,"closed_at"?: string | null,"created_at"?: string,"day"?: string | null,"id"?: string,"info"?: NonNullable<Json>,"institution_id"?: string,"key"?: string,"lead_id"?: string | null,"lead_ids"?: (string)[],"marked_at"?: string | null,"marked_by"?: string | null,"rule"?: string,"severity"?: string,"snooze_until"?: string | null,"status"?: string,"updated_at"?: string,"user_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "supervisor_findings_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "supervisor_findings_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"supervisor_reports": {
                  Row: {
                    "created_at": string,"data": NonNullable<Json>,"id": string,"institution_id": string,"kind": string,"model": string | null,"period": string,"provider": string | null,"reader": string | null,"subject": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"data"?: NonNullable<Json>,"id"?: string,"institution_id": string,"kind": string,"model"?: string | null,"period": string,"provider"?: string | null,"reader"?: string | null,"subject"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"data"?: NonNullable<Json>,"id"?: string,"institution_id"?: string,"kind"?: string,"model"?: string | null,"period"?: string,"provider"?: string | null,"reader"?: string | null,"subject"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "supervisor_reports_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"supervisor_runs": {
                  Row: {
                    "brief_day": string | null,"day_end_day": string | null,"institution_id": string,"last_fixed": number,"last_heavy": string | null,"last_new": number,"last_run": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "brief_day"?: string | null,"day_end_day"?: string | null,"institution_id": string,"last_fixed"?: number,"last_heavy"?: string | null,"last_new"?: number,"last_run"?: string | null
                  }
                  Update: {
                    "brief_day"?: string | null,"day_end_day"?: string | null,"institution_id"?: string,"last_fixed"?: number,"last_heavy"?: string | null,"last_new"?: number,"last_run"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "supervisor_runs_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: true
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"support_grants": {
                  Row: {
                    "access": string,"act_as_role": string,"break_glass": boolean,"decided_at": string | null,"decided_by": string | null,"ended_by": string | null,"ends_at": string | null,"hours": number,"id": string,"institution_id": string,"purpose": string,"requested_at": string,"requested_by": string | null,"status": string,"topic_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "access"?: string,"act_as_role"?: string,"break_glass"?: boolean,"decided_at"?: string | null,"decided_by"?: string | null,"ended_by"?: string | null,"ends_at"?: string | null,"hours"?: number,"id"?: string,"institution_id": string,"purpose": string,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"topic_id"?: string | null
                  }
                  Update: {
                    "access"?: string,"act_as_role"?: string,"break_glass"?: boolean,"decided_at"?: string | null,"decided_by"?: string | null,"ended_by"?: string | null,"ends_at"?: string | null,"hours"?: number,"id"?: string,"institution_id"?: string,"purpose"?: string,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"topic_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "support_grants_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "support_grants_topic_id_fkey"
      columns: ["topic_id"]
isOneToOne: false
      referencedRelation: "feedback"
      referencedColumns: ["id"]
    }
                  ]
                },"tags": {
                  Row: {
                    "color": string | null,"id": string,"institution_id": string,"is_active": boolean,"name": string,"sort_order": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "color"?: string | null,"id"?: string,"institution_id": string,"is_active"?: boolean,"name": string,"sort_order"?: number,"updated_at"?: string
                  }
                  Update: {
                    "color"?: string | null,"id"?: string,"institution_id"?: string,"is_active"?: boolean,"name"?: string,"sort_order"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "tags_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"team_members": {
                  Row: {
                    "id": number,"institution_id": string,"team_id": string,"user_id": string,"valid_from": string,"valid_to": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: never,"institution_id": string,"team_id": string,"user_id": string,"valid_from"?: string,"valid_to"?: string | null
                  }
                  Update: {
                    "id"?: never,"institution_id"?: string,"team_id"?: string,"user_id"?: string,"valid_from"?: string,"valid_to"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "team_members_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "team_members_team_id_fkey"
      columns: ["team_id"]
isOneToOne: false
      referencedRelation: "teams"
      referencedColumns: ["id"]
    }
                  ]
                },"teams": {
                  Row: {
                    "archived_at": string | null,"branch_id": string | null,"created_at": string,"id": string,"institution_id": string,"leader_id": string,"name": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"branch_id"?: string | null,"created_at"?: string,"id"?: string,"institution_id": string,"leader_id": string,"name": string,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"branch_id"?: string | null,"created_at"?: string,"id"?: string,"institution_id"?: string,"leader_id"?: string,"name"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "teams_branch_id_fkey"
      columns: ["branch_id"]
isOneToOne: false
      referencedRelation: "branches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "teams_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"terminology": {
                  Row: {
                    "bn": string | null,"en": string | null,"en_plural": string | null,"institution_id": string,"key": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "bn"?: string | null,"en"?: string | null,"en_plural"?: string | null,"institution_id": string,"key": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "bn"?: string | null,"en"?: string | null,"en_plural"?: string | null,"institution_id"?: string,"key"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "terminology_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "terminology_key_fkey"
      columns: ["key"]
isOneToOne: false
      referencedRelation: "terminology_keys"
      referencedColumns: ["key"]
    }
                  ]
                },"terminology_keys": {
                  Row: {
                    "bn": string,"en": string,"en_plural": string | null,"group_key": string,"key": string,"max_length": number,"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "bn": string,"en": string,"en_plural"?: string | null,"group_key": string,"key": string,"max_length"?: number,"sort"?: number
                  }
                  Update: {
                    "bn"?: string,"en"?: string,"en_plural"?: string | null,"group_key"?: string,"key"?: string,"max_length"?: number,"sort"?: number
                  }
                  Relationships: [
                    
                  ]
                },"test_marks": {
                  Row: {
                    "absent": boolean,"admit_card_no": string,"entered_at": string | null,"entered_by": string | null,"id": string,"institution_id": string,"lead_id": string,"marks": number | null,"reminded_for": string | null,"room": string | null,"self_booked": boolean,"slot_id": string | null,"test_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "absent"?: boolean,"admit_card_no": string,"entered_at"?: string | null,"entered_by"?: string | null,"id"?: string,"institution_id": string,"lead_id": string,"marks"?: number | null,"reminded_for"?: string | null,"room"?: string | null,"self_booked"?: boolean,"slot_id"?: string | null,"test_id": string
                  }
                  Update: {
                    "absent"?: boolean,"admit_card_no"?: string,"entered_at"?: string | null,"entered_by"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string,"marks"?: number | null,"reminded_for"?: string | null,"room"?: string | null,"self_booked"?: boolean,"slot_id"?: string | null,"test_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "test_marks_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "test_marks_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "test_marks_slot_id_fkey"
      columns: ["slot_id"]
isOneToOne: false
      referencedRelation: "test_slots"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "test_marks_test_id_fkey"
      columns: ["test_id"]
isOneToOne: false
      referencedRelation: "admission_tests"
      referencedColumns: ["id"]
    }
                  ]
                },"test_slots": {
                  Row: {
                    "capacity": number,"created_at": string,"id": string,"institution_id": string,"place": string | null,"starts_at": string,"test_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "capacity": number,"created_at"?: string,"id"?: string,"institution_id": string,"place"?: string | null,"starts_at": string,"test_id": string
                  }
                  Update: {
                    "capacity"?: number,"created_at"?: string,"id"?: string,"institution_id"?: string,"place"?: string | null,"starts_at"?: string,"test_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "test_slots_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "test_slots_test_id_fkey"
      columns: ["test_id"]
isOneToOne: false
      referencedRelation: "admission_tests"
      referencedColumns: ["id"]
    }
                  ]
                },"user_events": {
                  Row: {
                    "action": string,"actor_id": string | null,"at": string,"details": NonNullable<Json>,"id": number,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"actor_id"?: string | null,"at"?: string,"details"?: NonNullable<Json>,"id"?: never,"user_id": string
                  }
                  Update: {
                    "action"?: string,"actor_id"?: string | null,"at"?: string,"details"?: NonNullable<Json>,"id"?: never,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"user_help_state": {
                  Row: {
                    "key": string,"seen_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "key": string,"seen_at"?: string,"user_id": string
                  }
                  Update: {
                    "key"?: string,"seen_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"user_sessions": {
                  Row: {
                    "app_version": string | null,"created_at": string,"device_key": string | null,"ip_prefix": string | null,"label": string | null,"last_seen_at": string,"mfa_at": string | null,"platform": string,"revoke_reason": string | null,"revoked_at": string | null,"revoked_by": string | null,"session_id": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "app_version"?: string | null,"created_at"?: string,"device_key"?: string | null,"ip_prefix"?: string | null,"label"?: string | null,"last_seen_at"?: string,"mfa_at"?: string | null,"platform"?: string,"revoke_reason"?: string | null,"revoked_at"?: string | null,"revoked_by"?: string | null,"session_id": string,"user_id": string
                  }
                  Update: {
                    "app_version"?: string | null,"created_at"?: string,"device_key"?: string | null,"ip_prefix"?: string | null,"label"?: string | null,"last_seen_at"?: string,"mfa_at"?: string | null,"platform"?: string,"revoke_reason"?: string | null,"revoked_at"?: string | null,"revoked_by"?: string | null,"session_id"?: string,"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"wa_opens": {
                  Row: {
                    "away_sec": number | null,"call_log_id": string | null,"client_id": string,"created_at": string,"edited": boolean,"estimated_sent": boolean | null,"id": string,"institution_id": string,"lead_id": string,"opened_at": string,"result": string,"returned_at": string | null,"source": string,"template_id": string | null,"user_id": string,"with_text": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "away_sec"?: number | null,"call_log_id"?: string | null,"client_id": string,"created_at"?: string,"edited"?: boolean,"estimated_sent"?: never,"id"?: string,"institution_id": string,"lead_id": string,"opened_at": string,"result"?: string,"returned_at"?: string | null,"source"?: string,"template_id"?: string | null,"user_id"?: string,"with_text"?: boolean
                  }
                  Update: {
                    "away_sec"?: number | null,"call_log_id"?: string | null,"client_id"?: string,"created_at"?: string,"edited"?: boolean,"estimated_sent"?: never,"id"?: string,"institution_id"?: string,"lead_id"?: string,"opened_at"?: string,"result"?: string,"returned_at"?: string | null,"source"?: string,"template_id"?: string | null,"user_id"?: string,"with_text"?: boolean
                  }
                  Relationships: [
                    {
      foreignKeyName: "wa_opens_call_log_id_fkey"
      columns: ["call_log_id"]
isOneToOne: false
      referencedRelation: "call_logs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "wa_opens_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "wa_opens_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "wa_opens_template_id_fkey"
      columns: ["template_id"]
isOneToOne: false
      referencedRelation: "message_templates"
      referencedColumns: ["id"]
    }
                  ]
                },"waitlist_entries": {
                  Row: {
                    "academic_year_id": string | null,"added_at": string,"added_by": string | null,"batch_id": string | null,"close_note": string | null,"closed_at": string | null,"closed_by": string | null,"course_id": string,"id": string,"institution_id": string,"lead_id": string,"note": string | null,"offer_expires_at": string | null,"offered_at": string | null,"priority": boolean,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "academic_year_id"?: string | null,"added_at"?: string,"added_by"?: string | null,"batch_id"?: string | null,"close_note"?: string | null,"closed_at"?: string | null,"closed_by"?: string | null,"course_id": string,"id"?: string,"institution_id": string,"lead_id": string,"note"?: string | null,"offer_expires_at"?: string | null,"offered_at"?: string | null,"priority"?: boolean,"status"?: string
                  }
                  Update: {
                    "academic_year_id"?: string | null,"added_at"?: string,"added_by"?: string | null,"batch_id"?: string | null,"close_note"?: string | null,"closed_at"?: string | null,"closed_by"?: string | null,"course_id"?: string,"id"?: string,"institution_id"?: string,"lead_id"?: string,"note"?: string | null,"offer_expires_at"?: string | null,"offered_at"?: string | null,"priority"?: boolean,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "waitlist_entries_academic_year_id_fkey"
      columns: ["academic_year_id"]
isOneToOne: false
      referencedRelation: "academic_years"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "waitlist_entries_batch_id_fkey"
      columns: ["batch_id"]
isOneToOne: false
      referencedRelation: "batches"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "waitlist_entries_course_id_fkey"
      columns: ["course_id"]
isOneToOne: false
      referencedRelation: "courses"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "waitlist_entries_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "waitlist_entries_lead_id_fkey"
      columns: ["lead_id"]
isOneToOne: false
      referencedRelation: "leads"
      referencedColumns: ["id"]
    }
                  ]
                },"webhook_deliveries": {
                  Row: {
                    "attempts": number,"created_at": string,"done_at": string | null,"event": string,"id": string,"institution_id": string,"next_at": string,"payload": NonNullable<Json>,"request_id": number | null,"response_code": number | null,"response_text": string | null,"sent_at": string | null,"status": string,"webhook_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "attempts"?: number,"created_at"?: string,"done_at"?: string | null,"event": string,"id"?: string,"institution_id": string,"next_at"?: string,"payload": NonNullable<Json>,"request_id"?: number | null,"response_code"?: number | null,"response_text"?: string | null,"sent_at"?: string | null,"status"?: string,"webhook_id": string
                  }
                  Update: {
                    "attempts"?: number,"created_at"?: string,"done_at"?: string | null,"event"?: string,"id"?: string,"institution_id"?: string,"next_at"?: string,"payload"?: NonNullable<Json>,"request_id"?: number | null,"response_code"?: number | null,"response_text"?: string | null,"sent_at"?: string | null,"status"?: string,"webhook_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "webhook_deliveries_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "webhook_deliveries_webhook_id_fkey"
      columns: ["webhook_id"]
isOneToOne: false
      referencedRelation: "webhooks"
      referencedColumns: ["id"]
    }
                  ]
                },"webhooks": {
                  Row: {
                    "active": boolean,"created_at": string,"created_by": string | null,"disabled_reason": string | null,"events": (string)[],"fail_streak": number,"id": string,"institution_id": string,"last_error": string | null,"last_ok_at": string | null,"name": string,"url": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"created_at"?: string,"created_by"?: string | null,"disabled_reason"?: string | null,"events": (string)[],"fail_streak"?: number,"id"?: string,"institution_id": string,"last_error"?: string | null,"last_ok_at"?: string | null,"name": string,"url": string
                  }
                  Update: {
                    "active"?: boolean,"created_at"?: string,"created_by"?: string | null,"disabled_reason"?: string | null,"events"?: (string)[],"fail_streak"?: number,"id"?: string,"institution_id"?: string,"last_error"?: string | null,"last_ok_at"?: string | null,"name"?: string,"url"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "webhooks_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    }
                  ]
                },"whats_new": {
                  Row: {
                    "created_at": string,"items_bn": (string)[],"items_en": (string)[],"key": string,"min_version_code": number,"released_on": string,"title_bn": string,"title_en": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"items_bn"?: (string)[],"items_en"?: (string)[],"key": string,"min_version_code"?: number,"released_on": string,"title_bn": string,"title_en": string
                  }
                  Update: {
                    "created_at"?: string,"items_bn"?: (string)[],"items_en"?: (string)[],"key"?: string,"min_version_code"?: number,"released_on"?: string,"title_bn"?: string,"title_en"?: string
                  }
                  Relationships: [
                    
                  ]
                },"year_closures": {
                  Row: {
                    "academic_year_id": string,"closed_at": string,"closed_by": string | null,"id": string,"institution_id": string,"moves": NonNullable<Json>,"plan": NonNullable<Json>,"summary": NonNullable<Json>,"to_year_id": string | null,"undone_at": string | null,"undone_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "academic_year_id": string,"closed_at"?: string,"closed_by"?: string | null,"id"?: string,"institution_id": string,"moves"?: NonNullable<Json>,"plan": NonNullable<Json>,"summary"?: NonNullable<Json>,"to_year_id"?: string | null,"undone_at"?: string | null,"undone_by"?: string | null
                  }
                  Update: {
                    "academic_year_id"?: string,"closed_at"?: string,"closed_by"?: string | null,"id"?: string,"institution_id"?: string,"moves"?: NonNullable<Json>,"plan"?: NonNullable<Json>,"summary"?: NonNullable<Json>,"to_year_id"?: string | null,"undone_at"?: string | null,"undone_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "year_closures_academic_year_id_fkey"
      columns: ["academic_year_id"]
isOneToOne: false
      referencedRelation: "academic_years"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "year_closures_institution_id_fkey"
      columns: ["institution_id"]
isOneToOne: false
      referencedRelation: "institutions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "year_closures_to_year_id_fkey"
      columns: ["to_year_id"]
isOneToOne: false
      referencedRelation: "academic_years"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "academic_year_save":
{ Args: { "p_id": string,"p_row": Json }; Returns: string
                           },
"academic_year_set_current":
{ Args: { "p_id": string }; Returns: undefined
                           },
"academic_years_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"accept_invitation":
{ Args: { "p_code"?: string,"p_token"?: string }; Returns: Json
                           },
"account_is_deleted":
{ Args: { "p_user_id": string }; Returns: boolean
                           },
"active_call_locks":
{ Args: { "p_lead_ids": (string)[] }; Returns: Json
                           },
"activity_counts":
{ Args: { "p_from": string,"p_q"?: string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"activity_feed":
{ Args: { "p_before_at"?: string,"p_before_id"?: number,"p_from": string,"p_kinds"?: (string)[],"p_q"?: string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"activity_groups":
{ Args: { "p_before_at"?: string,"p_before_id"?: number,"p_from": string,"p_kinds"?: (string)[],"p_q"?: string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"activity_window":
{ Args: { "p_spec": Json,"p_tz": string }; Returns: {
              "hi": string,"lo": string
            }[]
                           },
"add_call_note":
{ Args: { "p_call_id": string,"p_note": string }; Returns: undefined
                           },
"add_lead_note":
{ Args: { "p_ids": (string)[],"p_text": string }; Returns: Json
                           },
"add_lead_phone":
{ Args: { "p_lead_id": string,"p_phone": string }; Returns: undefined
                           },
"add_negotiation_event":
{ Args: { "p_amount": number,"p_kind": string,"p_neg_id": string,"p_note"?: string }; Returns: undefined
                           },
"admin_set_user_email":
{ Args: { "p_email": string,"p_user_id": string }; Returns: undefined
                           },
"admission_batches":
{ Args: { "p_course_id": string,"p_year_id"?: string }; Returns: Json
                           },
"admission_form":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"admission_paper_delete":
{ Args: { "p_id": string }; Returns: string
                           },
"admission_paper_save":
{ Args: { "p_id": string,"p_row": Json }; Returns: string
                           },
"admission_papers_reorder":
{ Args: { "p_ids": (string)[] }; Returns: undefined
                           },
"ai_chance_can_view":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"ai_chance_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"ai_chance_counts":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"ai_chance_fail":
{ Args: { "p_error": string,"p_lead_id": string,"p_retry"?: boolean }; Returns: undefined
                           },
"ai_chance_get":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"ai_chance_queue":
{ Args: { "p_kind": string,"p_now"?: boolean,"p_older_days"?: number }; Returns: number
                           },
"ai_chance_release":
{ Args: { "p_error"?: string,"p_lead_id": string }; Returns: undefined
                           },
"ai_chance_request":
{ Args: { "p_force"?: boolean,"p_lead_id": string }; Returns: Json
                           },
"ai_chance_request_many":
{ Args: { "p_force"?: boolean,"p_lead_ids": (string)[] }; Returns: Json
                           },
"ai_chance_save":
{ Args: { "p_answer": Json,"p_counts"?: boolean,"p_lead_id": string,"p_model": string,"p_provider": string,"p_side_note"?: string }; Returns: undefined
                           },
"ai_chance_stop":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_chance_today":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"ai_credit_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"ai_credit_fail":
{ Args: { "p_error": string,"p_lead_id": string,"p_retry"?: boolean }; Returns: undefined
                           },
"ai_credit_get":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"ai_credit_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"ai_credit_queue_all":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"ai_credit_redo":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"ai_credit_release":
{ Args: { "p_error"?: string,"p_lead_id": string }; Returns: undefined
                           },
"ai_credit_save":
{ Args: { "p_confidence": string,"p_counts"?: boolean,"p_decisive": string,"p_lead_id": string,"p_model": string,"p_provider": string,"p_shares": Json,"p_side_note"?: string }; Returns: undefined
                           },
"ai_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"ai_key_remove":
{ Args: { "p_provider": string }; Returns: undefined
                           },
"ai_key_set":
{ Args: { "p_key": string,"p_provider": string }; Returns: Json
                           },
"ai_key_test":
{ Args: { "p_provider": string }; Returns: Json
                           },
"ai_mask":
{ Args: { "p_text": string }; Returns: string
                           },
"ai_worker_problem":
{ Args: { "p_error": string,"p_institution_id": string,"p_pause_minutes"?: number,"p_problem": string,"p_provider": string }; Returns: undefined
                           },
"ai_worker_test_done":
{ Args: { "p_error"?: string,"p_institution_id": string,"p_models"?: Json,"p_ok": boolean,"p_problem"?: string,"p_provider": string }; Returns: undefined
                           },
"ai_worker_tests_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"ai_worker_usage":
{ Args: { "p_cache_read"?: number,"p_cache_write"?: number,"p_failed"?: boolean,"p_feature": string,"p_in": number,"p_institution_id": string,"p_model": string,"p_out": number,"p_provider": string }; Returns: undefined
                           },
"announcement_dismiss":
{ Args: { "p_id": string }; Returns: undefined
                           },
"api_key_create":
{ Args: { "p_name": string,"p_source_key"?: string }; Returns: Json
                           },
"api_key_revoke":
{ Args: { "p_id": string }; Returns: undefined
                           },
"api_lead_create":
{ Args: { "p_key": string,"p_lead": Json }; Returns: Json
                           },
"app_brand":
{ Args: { "p_institution_id": string }; Returns: Json
                           },
"app_version_policy":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"applicant_feedback_save":
{ Args: { "p": Json,"p_version": number }; Returns: Json
                           },
"applicant_feedback_settings":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"apply_pack":
{ Args: { "p_level_key": string,"p_pack_id": string,"p_preview"?: boolean }; Returns: Json
                           },
"approval_cancel":
{ Args: { "p_id": string }; Returns: undefined
                           },
"approval_decide":
{ Args: { "p_approve": boolean,"p_comment"?: string,"p_id": string }; Returns: Json
                           },
"approval_flow_save":
{ Args: { "p": Json,"p_kind": string }; Returns: undefined
                           },
"approval_flows_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"approvals_inbox":
{ Args: { "p_filter"?: string }; Returns: Json
                           },
"approvals_to_answer":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"archive_field":
{ Args: { "p_archived": boolean,"p_id": string }; Returns: undefined
                           },
"bank_delete":
{ Args: { "p_ids": (string)[] }; Returns: number
                           },
"bank_directory":
{ Args: { "p_since"?: string }; Returns: Json
                           },
"bank_history":
{ Args: { "p_id": string }; Returns: Json
                           },
"bank_ids":
{ Args: { "p_dnc"?: boolean,"p_list_id"?: string,"p_no_list"?: boolean,"p_q"?: string,"p_resting"?: boolean,"p_tab"?: string }; Returns: (string)[]
                           },
"bank_import":
{ Args: { "p_list_id": string,"p_rows": Json }; Returns: Json
                           },
"bank_list":
{ Args: { "p_dnc"?: boolean,"p_list_id"?: string,"p_no_list"?: boolean,"p_offset"?: number,"p_q"?: string,"p_resting"?: boolean,"p_tab"?: string }; Returns: Json
                           },
"bank_list_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"bank_list_save":
{ Args: { "p_id": string,"p_name": string }; Returns: string
                           },
"bank_pull":
{ Args: { "p_assignees"?: (string)[],"p_course_id"?: string,"p_ids": (string)[],"p_stage_id"?: string }; Returns: Json
                           },
"bank_return":
{ Args: { "p_lead_ids": (string)[],"p_reason": string,"p_rest_days"?: number }; Returns: Json
                           },
"bank_set":
{ Args: { "p_action": string,"p_ids": (string)[],"p_list_id"?: string }; Returns: number
                           },
"bank_summary":
{ Args: { "p_tab"?: string }; Returns: Json
                           },
"batch_section_save":
{ Args: { "p_active"?: boolean,"p_batch_id": string,"p_id": string,"p_name": string }; Returns: string
                           },
"bd_mobile":
{ Args: { "p_text": string }; Returns: string
                           },
"bd_mobiles":
{ Args: { "p_text": string }; Returns: (string)[]
                           },
"billing_auto_renew":
{ Args: { "p_on": boolean }; Returns: undefined
                           },
"billing_checkout":
{ Args: { "p_buyer"?: Json,"p_coupon"?: string,"p_period": string,"p_plan": string }; Returns: Json
                           },
"billing_gateway_begin":
{ Args: { "p_gateway": string,"p_token": string }; Returns: Json
                           },
"billing_gateway_finish":
{ Args: { "p_amount": number,"p_reason": string,"p_ref": string,"p_status": string,"p_txn": string }; Returns: Json
                           },
"billing_gateway_lookup":
{ Args: { "p_ref": string }; Returns: Json
                           },
"billing_gateway_note":
{ Args: { "p_detail": Json,"p_kind": string,"p_ref": string }; Returns: undefined
                           },
"billing_gateway_started":
{ Args: { "p_amount": number,"p_gateway": string,"p_ref": string,"p_token": string }; Returns: Json
                           },
"billing_page":
{ Args: { "p_token": string }; Returns: Json
                           },
"billing_payment_settle":
{ Args: { "p_amount": number,"p_gateway": string,"p_method": string,"p_reason"?: string,"p_ref": string,"p_status": string,"p_token": string }; Returns: Json
                           },
"billing_plan_schedule":
{ Args: { "p_period": string,"p_plan": string }; Returns: Json
                           },
"billing_plan_schedule_cancel":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"billing_quote":
{ Args: { "p_coupon"?: string,"p_period": string,"p_plan": string }; Returns: Json
                           },
"billing_slip_add":
{ Args: { "p_note"?: string,"p_path": string,"p_token": string }; Returns: Json
                           },
"billing_slip_folder_ok":
{ Args: { "p_name": string }; Returns: boolean
                           },
"billing_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"block_add":
{ Args: { "p_days"?: number,"p_kind": string,"p_reason"?: string,"p_value": string }; Returns: string
                           },
"block_import":
{ Args: { "p_numbers": (string)[] }; Returns: Json
                           },
"block_remove":
{ Args: { "p_kind": string,"p_value": string }; Returns: undefined
                           },
"blocks_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"boot_info":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"branch_save":
{ Args: { "p_code"?: string,"p_id": string,"p_name": string }; Returns: string
                           },
"branch_set_active":
{ Args: { "p_active": boolean,"p_id": string }; Returns: undefined
                           },
"branches_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"builder_fields":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"builder_report":
{ Args: { "p": Json }; Returns: Json
                           },
"builder_save":
{ Args: { "p_config": Json,"p_id": string,"p_name": string,"p_shared"?: boolean }; Returns: string
                           },
"bulk_mark_lost":
{ Args: { "p_competitor_id"?: string,"p_competitor_text"?: string,"p_ids": (string)[],"p_note"?: string,"p_reason_id": string,"p_sub_reason_id"?: string }; Returns: Json
                           },
"bulk_move_lead_stage":
{ Args: { "p_due_at"?: string,"p_ids": (string)[],"p_note"?: string,"p_stage_id": string }; Returns: Json
                           },
"bulk_set_rating":
{ Args: { "p_ids": (string)[],"p_rating": string }; Returns: Json
                           },
"bulk_tags":
{ Args: { "p_add"?: (string)[],"p_ids": (string)[],"p_remove"?: (string)[] }; Returns: Json
                           },
"call_heatmap":
{ Args: { "p_from": string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"call_sync_health":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"campaign_stats":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"can_cancel_admission":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_compare":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_edit_lead":
{ Args: { "p_assigned_to": string,"p_institution_id": string }; Returns: boolean
                           },
"can_import_contacts":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_mark_admitted":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_message":
{ Args: { "p_at"?: string,"p_channel": string,"p_class": string,"p_kind": string,"p_value": string }; Returns: Json
                           },
"can_officer":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_see_activity":
{ Args: { "p_user": string }; Returns: boolean
                           },
"can_see_contribution":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_see_reports":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_see_staff_photo":
{ Args: { "p_user_id": string }; Returns: boolean
                           },
"can_see_students":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_sync_calls":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_take_payment":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_use_board":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_use_fees":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_void_payment":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"can_write":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"cancel_admission":
{ Args: { "p_lead_id": string,"p_note"?: string,"p_reason": string }; Returns: undefined
                           },
"cancel_closing":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"cancel_discount":
{ Args: { "p_id": string }; Returns: undefined
                           },
"cancel_follow_up":
{ Args: { "p_lead_id": string }; Returns: undefined
                           },
"cancel_visit":
{ Args: { "p_lead_id": string }; Returns: undefined
                           },
"change_invitation_role":
{ Args: { "p_id": string,"p_role_key": string }; Returns: undefined
                           },
"change_log_people":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"chat_delete":
{ Args: { "p_message": string }; Returns: undefined
                           },
"chat_get":
{ Args: { "p_before"?: string,"p_chat_user"?: string,"p_limit"?: number }; Returns: Json
                           },
"chat_inbox":
{ Args: { "p_limit"?: number,"p_search"?: string }; Returns: Json
                           },
"chat_mark_read":
{ Args: { "p_chat_user"?: string }; Returns: undefined
                           },
"chat_open_topics":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"chat_react":
{ Args: { "p_emoji": string,"p_message": string }; Returns: Json
                           },
"chat_send":
{ Args: { "p_body"?: string,"p_chat_user"?: string,"p_files"?: Json,"p_info"?: Json,"p_reply_to"?: string,"p_topic_kind"?: string }; Returns: string
                           },
"chat_topic_status":
{ Args: { "p_status": string,"p_topic": string }; Returns: undefined
                           },
"chat_unread":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"check_my_password":
{ Args: { "p_password": string }; Returns: boolean
                           },
"class_save":
{ Args: { "p_active"?: boolean,"p_branch_id": string,"p_department_id": string,"p_id": string,"p_name": string }; Returns: string
                           },
"class_section_save":
{ Args: { "p_active"?: boolean,"p_class_id": string,"p_id": string,"p_name": string }; Returns: string
                           },
"collection_payments":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"collection_report":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"compare_can":
{ Args: { "p_user": string }; Returns: boolean
                           },
"compare_drilldown":
{ Args: { "p_filters"?: Json,"p_from": string,"p_metric": string,"p_offset"?: number,"p_to": string,"p_user": string }; Returns: Json
                           },
"compare_money":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"compare_report":
{ Args: { "p": Json }; Returns: Json
                           },
"compare_trend":
{ Args: { "p": Json,"p_metric": string }; Returns: Json
                           },
"competitor_merge":
{ Args: { "p_from": string,"p_into": string }; Returns: number
                           },
"competitor_save":
{ Args: { "p_id": string,"p_row": Json }; Returns: string
                           },
"concession_type_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"concession_type_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"concession_types_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"concessions_for":
{ Args: { "p_neg_id": string }; Returns: Json
                           },
"config_history":
{ Args: { "p_before"?: string,"p_kind"?: string,"p_limit"?: number }; Returns: Json
                           },
"config_rollback":
{ Args: { "p_id": string }; Returns: Json
                           },
"config_version_get":
{ Args: { "p_id": string }; Returns: Json
                           },
"consent_get":
{ Args: { "p_kind": string,"p_value": string }; Returns: Json
                           },
"consent_record":
{ Args: { "p_action": string,"p_channels": (string)[],"p_kind": string,"p_method": string,"p_note"?: string,"p_value": string }; Returns: Json
                           },
"contrib_person":
{ Args: { "p_from": string,"p_to": string,"p_user": string }; Returns: Json
                           },
"contrib_set_manual":
{ Args: { "p_lead": string,"p_shares": Json }; Returns: Json
                           },
"contrib_student":
{ Args: { "p_lead": string }; Returns: Json
                           },
"contrib_students":
{ Args: { "p_course"?: string,"p_from": string,"p_search"?: string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"contrib_summary":
{ Args: { "p_course"?: string,"p_from": string,"p_to": string }; Returns: Json
                           },
"crash_inbox":
{ Args: { "p_show_solved"?: boolean }; Returns: Json
                           },
"create_institution":
{ Args: { "p_accept_terms_version": string,"p_name": string,"p_name_bn"?: string,"p_phone": string,"p_slug": string }; Returns: Json
                           },
"create_invitation":
{ Args: { "p_expires_in_days"?: number,"p_language"?: string,"p_max_uses"?: number,"p_method": string,"p_name_hint"?: string,"p_role_key": string,"p_scope"?: Json,"p_target": string,"p_team_lead_id"?: string }; Returns: Json
                           },
"create_lead":
{ Args: { "p_course_ids"?: (string)[],"p_request_id"?: string,"p_row": Json,"p_tag_ids"?: (string)[] }; Returns: string
                           },
"credit_adjust":
{ Args: { "p_points": number,"p_reason": string,"p_user": string }; Returns: undefined
                           },
"credit_breakdown":
{ Args: { "p_from": string,"p_to": string,"p_user": string }; Returns: Json
                           },
"credit_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"credit_topup_checkout":
{ Args: { "p_pack": string }; Returns: Json
                           },
"credits_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"current_institution_id":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"current_role_key":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"dashboard_trend":
{ Args: { "p_from": string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"day_range":
{ Args: { "p": Json }; Returns: unknown
                           },
"decide_discount":
{ Args: { "p_approve": boolean,"p_id": string,"p_note"?: string }; Returns: undefined
                           },
"delete_call_log":
{ Args: { "p_call_id": string,"p_reason"?: string }; Returns: number
                           },
"delete_call_note":
{ Args: { "p_call_id": string,"p_reason"?: string }; Returns: number
                           },
"delete_field":
{ Args: { "p_id": string }; Returns: undefined
                           },
"delete_leads":
{ Args: { "p_ids": (string)[],"p_restore"?: boolean }; Returns: number
                           },
"delete_my_account":
{ Args: { "p_password": string,"p_reason"?: string }; Returns: Json
                           },
"delete_role":
{ Args: { "p_key": string }; Returns: Json
                           },
"deleted_leads":
{ Args: { "p_offset"?: number,"p_q"?: string }; Returns: Json
                           },
"department_save":
{ Args: { "p_active"?: boolean,"p_branch_id": string,"p_classes"?: (string)[],"p_code"?: string,"p_id": string,"p_level_id"?: string,"p_name": string }; Returns: string
                           },
"discount_queue":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"discounts_to_answer":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"document_issue":
{ Args: { "p_doc_type": string,"p_language"?: string,"p_lead_id": string,"p_ref"?: string }; Returns: Json
                           },
"document_template_save":
{ Args: { "p": Json,"p_doc_type": string,"p_language": string }; Returns: number
                           },
"document_templates_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"document_void":
{ Args: { "p_id": string }; Returns: undefined
                           },
"drive_claim":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"drive_connect_back":
{ Args: { "p_google": Json,"p_state": string }; Returns: string
                           },
"drive_connect_code":
{ Args: { "p_code": string }; Returns: boolean
                           },
"drive_connect_open":
{ Args: { "p_state": string }; Returns: boolean
                           },
"drive_connect_start":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"drive_do":
{ Args: { "p_do": string }; Returns: undefined
                           },
"drive_done":
{ Args: { "p_do": string,"p_email"?: string,"p_error"?: string,"p_folder"?: string,"p_id": string,"p_problem"?: string }; Returns: undefined
                           },
"drive_file_done":
{ Args: { "p_error"?: string,"p_file"?: string,"p_folders"?: Json,"p_id": string,"p_problem"?: string }; Returns: undefined
                           },
"drive_file_where":
{ Args: { "p_id": string }; Returns: Json
                           },
"drive_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"drive_trashed":
{ Args: { "p_files": (string)[],"p_id": string }; Returns: undefined
                           },
"due_follow_ups":
{ Args: { "p_limit"?: number,"p_offset"?: number,"p_scope"?: string }; Returns: Json
                           },
"email_admin_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"email_batch_cancel":
{ Args: { "p_batch": string }; Returns: number
                           },
"email_batch_detail":
{ Args: { "p_batch": string,"p_status"?: string }; Returns: Json
                           },
"email_batches_list":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"email_bulk_can":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"email_can_send":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"email_domain_due":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"email_domain_result":
{ Args: { "p_checks": Json,"p_from_address": string,"p_id": string }; Returns: number
                           },
"email_events_in":
{ Args: { "p_events": Json,"p_token": string }; Returns: number
                           },
"email_file_add":
{ Args: { "p_mime": string,"p_name": string,"p_path": string,"p_size": number }; Returns: string
                           },
"email_file_path_ok":
{ Args: { "p_name": string }; Returns: boolean
                           },
"email_hook":
{ Args: { "p_token": string }; Returns: Json
                           },
"email_hook_key_save":
{ Args: { "p_id": string,"p_key": string }; Returns: undefined
                           },
"email_provider_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"email_provider_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"email_send":
{ Args: { "p": Json }; Returns: Json
                           },
"email_send_test":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"email_status":
{ Args: { "p_id": number }; Returns: Json
                           },
"email_unsuppress":
{ Args: { "p_email": string }; Returns: undefined
                           },
"email_worker_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"email_worker_done":
{ Args: { "p_content": string,"p_error"?: string,"p_id": number,"p_status": number }; Returns: undefined
                           },
"end_call_lock":
{ Args: { "p_lead_id"?: string }; Returns: undefined
                           },
"event_capture":
{ Args: { "p": Json,"p_event": string }; Returns: Json
                           },
"event_close":
{ Args: { "p_event": string,"p_preview"?: boolean }; Returns: Json
                           },
"event_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"event_follow_options":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"event_get":
{ Args: { "p_id": string }; Returns: Json
                           },
"event_leads":
{ Args: { "p_event": string,"p_offset"?: number }; Returns: Json
                           },
"event_phone_hint":
{ Args: { "p_phone": string }; Returns: Json
                           },
"event_report":
{ Args: { "p_event": string }; Returns: Json
                           },
"event_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"events_access":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"events_compare":
{ Args: { "p_year"?: number }; Returns: Json
                           },
"events_list":
{ Args: { "p_tab"?: string }; Returns: Json
                           },
"events_today":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"export_cancel":
{ Args: { "p_job_id": string }; Returns: undefined
                           },
"export_claim":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"export_count":
{ Args: { "p_filters"?: Json }; Returns: number
                           },
"export_leads":
{ Args: { "p_filters"?: Json,"p_limit"?: number,"p_offset"?: number,"p_own"?: boolean }; Returns: Json
                           },
"export_mark_downloaded":
{ Args: { "p_job_id": string }; Returns: undefined
                           },
"export_own_columns":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"export_page":
{ Args: { "p_after"?: string,"p_job_id": string,"p_limit"?: number,"p_table": string }; Returns: Json
                           },
"export_report":
{ Args: { "p_error"?: string,"p_job_id": string,"p_parts": Json,"p_progress": number,"p_row_counts": Json,"p_status": string }; Returns: string
                           },
"export_start":
{ Args: { "p_format"?: string,"p_scope"?: Json }; Returns: string
                           },
"export_tables":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"external_app_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"external_app_save":
{ Args: { "p": Json,"p_id": string,"p_lead_id": string }; Returns: string
                           },
"external_apps_import":
{ Args: { "p_dry"?: boolean,"p_portal": string,"p_rows": Json }; Returns: Json
                           },
"external_apps_list":
{ Args: { "p_portal"?: string,"p_result"?: string }; Returns: Json
                           },
"facebook_claim":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"facebook_connect_back":
{ Args: { "p_pages": Json,"p_state": string }; Returns: string
                           },
"facebook_connect_code":
{ Args: { "p_code": string }; Returns: Json
                           },
"facebook_connect_open":
{ Args: { "p_state": string }; Returns: boolean
                           },
"facebook_connect_start":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"facebook_events":
{ Args: { "p_events": Json }; Returns: number
                           },
"facebook_form_save":
{ Args: { "p": Json,"p_form": string }; Returns: undefined
                           },
"facebook_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"facebook_lead_failed":
{ Args: { "p_auth"?: boolean,"p_error": string,"p_leadgen": string }; Returns: undefined
                           },
"facebook_lead_save":
{ Args: { "p_lead": Json,"p_page": string }; Returns: string
                           },
"facebook_page_connect":
{ Args: { "p_code": string,"p_page": string }; Returns: undefined
                           },
"facebook_page_do":
{ Args: { "p_do": string,"p_page": string }; Returns: undefined
                           },
"facebook_page_done":
{ Args: { "p_auth"?: boolean,"p_do": string,"p_error"?: string,"p_forms"?: Json,"p_page": string }; Returns: undefined
                           },
"fee_apply_course_list":
{ Args: { "p_lead_id": string,"p_reason"?: string }; Returns: Json
                           },
"fee_attempt_refund":
{ Args: { "p_attempt": string,"p_reason": string }; Returns: Json
                           },
"fee_gateway_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"fee_gateway_save":
{ Args: { "p": Json }; Returns: undefined
                           },
"fee_pay_begin":
{ Args: { "p_token": string }; Returns: Json
                           },
"fee_pay_finish":
{ Args: { "p_amount": number,"p_reason": string,"p_ref": string,"p_status": string,"p_txn": string }; Returns: string
                           },
"fee_pay_lookup":
{ Args: { "p_ref": string }; Returns: Json
                           },
"fee_pay_started":
{ Args: { "p_amount": number,"p_gateway": string,"p_live": boolean,"p_ref": string,"p_token": string }; Returns: undefined
                           },
"fee_refund_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"fee_refund_done":
{ Args: { "p_id": string,"p_note"?: string,"p_reference"?: string,"p_status": string }; Returns: undefined
                           },
"fee_refund_info":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"fee_refund_resolve":
{ Args: { "p_id": string,"p_reference"?: string,"p_went": boolean }; Returns: undefined
                           },
"feedback_files_removed":
{ Args: { "p_ids": (string)[] }; Returns: number
                           },
"feedback_old_files":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"feedback_report":
{ Args: { "p_from": string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"fees_on":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"fields_list":
{ Args: { "p_entity"?: string }; Returns: Json
                           },
"fields_reorder":
{ Args: { "p_entity": string,"p_ids": (string)[] }; Returns: undefined
                           },
"find_leads_by_contact":
{ Args: { "p_exclude"?: string,"p_phone"?: string,"p_username"?: string,"p_whatsapp"?: string }; Returns: Json
                           },
"finish_visit":
{ Args: { "p_lead_id": string,"p_note"?: string,"p_result": string,"p_visited_at"?: string }; Returns: Json
                           },
"forget_my_device":
{ Args: { "p_device_id": string }; Returns: undefined
                           },
"forget_sync_device":
{ Args: { "p_device_id": string,"p_user": string }; Returns: undefined
                           },
"form_entries":
{ Args: { "p_before"?: string,"p_tab"?: string }; Returns: Json
                           },
"form_entries_held_count":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"form_entries_review":
{ Args: { "p_action": string,"p_ids": (string)[] }; Returns: Json
                           },
"form_protection_test":
{ Args: { "p_fields": Json,"p_form_key": string,"p_protection"?: Json }; Returns: Json
                           },
"form_settings":
{ Args: { "p_form_key": string }; Returns: Json
                           },
"forms_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"gateway_pending_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"gateway_refund_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"gateway_refund_done":
{ Args: { "p_id": string,"p_note"?: string,"p_reference"?: string,"p_status": string }; Returns: undefined
                           },
"get_form":
{ Args: { "p_form_key": string,"p_level_id"?: string }; Returns: Json
                           },
"get_modules":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_settings":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"get_terms":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"guardian_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"guardian_save":
{ Args: { "p": Json,"p_id": string,"p_lead_id": string }; Returns: string
                           },
"hand_over_leads":
{ Args: { "p_lead_ids": (string)[],"p_note"?: string,"p_tasks"?: Json,"p_to": string,"p_urgent"?: boolean }; Returns: Json
                           },
"handover_ack":
{ Args: { "p_id": string }; Returns: Json
                           },
"handover_cancel":
{ Args: { "p_id": string }; Returns: undefined
                           },
"handover_detail":
{ Args: { "p_id": string }; Returns: Json
                           },
"handover_people":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"handover_seen":
{ Args: { "p_id": string }; Returns: undefined
                           },
"handover_task_toggle":
{ Args: { "p_done": boolean,"p_task_id": string }; Returns: Json
                           },
"has_permission":
{ Args: { "p_perm": string }; Returns: boolean
                           },
"has_platform_permission":
{ Args: { "p_perm": string }; Returns: boolean
                           },
"help_bundle":
{ Args: { "p_since"?: string,"p_version_code": number }; Returns: Json
                           },
"help_note_save":
{ Args: { "p_id": string,"p_note": Json }; Returns: string
                           },
"help_vote":
{ Args: { "p_article_key": string,"p_comment"?: string,"p_helpful": boolean }; Returns: undefined
                           },
"holiday_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"holiday_save":
{ Args: { "p_id": string,"p_row": Json }; Returns: Json
                           },
"home_summary":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"import_history":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"import_leads":
{ Args: { "p_batch_id": string,"p_file_name": string,"p_first_row"?: number,"p_options": Json,"p_rows": Json }; Returns: Json
                           },
"inbound_link":
{ Args: { "p_channel": string,"p_rotate"?: boolean }; Returns: Json
                           },
"inbound_receive":
{ Args: { "p_body": string,"p_channel": string,"p_from": string,"p_provider_msg_id": string,"p_token": string }; Returns: Json
                           },
"institution_lifecycle":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"institution_profile":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"institution_profile_save":
{ Args: { "p": Json }; Returns: Json
                           },
"institution_readable":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"institution_status":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"institution_writable":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"integrations_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"invitation_preview":
{ Args: { "p_code"?: string,"p_token"?: string }; Returns: Json
                           },
"is_active_member":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"is_fake_mobile":
{ Args: { "p_mobile": string }; Returns: boolean
                           },
"is_platform_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"lead_approvals":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_calls":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_card_facts":
{ Args: { "p_lead_ids": (string)[] }; Returns: Json
                           },
"lead_creators":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"lead_documents":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_duplicate_groups":
{ Args: { "p_offset"?: number }; Returns: Json
                           },
"lead_duplicates_ignore":
{ Args: { "p_ids": (string)[] }; Returns: undefined
                           },
"lead_duplicates_of":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_email_bulk_send":
{ Args: { "p": Json }; Returns: Json
                           },
"lead_email_preview":
{ Args: { "p": Json }; Returns: Json
                           },
"lead_emails":
{ Args: { "p_lead": string }; Returns: Json
                           },
"lead_fee":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_file_add":
{ Args: { "p_ext": string,"p_id": string,"p_lead": string,"p_mime": string,"p_name": string,"p_paper"?: string,"p_size": number }; Returns: Json
                           },
"lead_file_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"lead_file_open":
{ Args: { "p_id": string }; Returns: Json
                           },
"lead_files_list":
{ Args: { "p_lead": string }; Returns: Json
                           },
"lead_files_zip":
{ Args: { "p_lead": string }; Returns: Json
                           },
"lead_filter_settings":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"lead_filters_save":
{ Args: { "p": Json,"p_version": number }; Returns: Json
                           },
"lead_get":
{ Args: { "p_id": string }; Returns: Json
                           },
"lead_guardians":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_media_add_ok":
{ Args: { "p_name": string }; Returns: boolean
                           },
"lead_media_file_ok":
{ Args: { "p_name": string }; Returns: boolean
                           },
"lead_papers":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_payment_links":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_pipeline":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_referrer":
{ Args: { "p_lead": string }; Returns: Json
                           },
"lead_report":
{ Args: { "p_course"?: string,"p_from": string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"lead_selection":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_share_info":
{ Args: { "p_ids": (string)[] }; Returns: Json
                           },
"lead_sms_bad_numbers":
{ Args: { "p": Json }; Returns: Json
                           },
"lead_sms_list":
{ Args: { "p_lead": string }; Returns: Json
                           },
"lead_sms_preview":
{ Args: { "p": Json }; Returns: Json
                           },
"lead_sms_send":
{ Args: { "p": Json }; Returns: Json
                           },
"lead_touches":
{ Args: { "p_lead_id": string,"p_limit"?: number }; Returns: Json
                           },
"lead_visible":
{ Args: { "p_assigned_to": string,"p_banked_at": string,"p_branch_id": string,"p_course_ids": (string)[],"p_created_by": string,"p_deleted_at": string,"p_institution_id": string,"p_merged_into": string }; Returns: boolean
                           },
"lead_visits_of":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_voice_notes":
{ Args: { "p_lead": string }; Returns: Json
                           },
"lead_wa_summary":
{ Args: { "p_lead": string }; Returns: Json
                           },
"lead_waitlist":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"lead_year_options":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"leaderboard":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"leaderboard_hide":
{ Args: { "p_hidden": boolean,"p_user": string }; Returns: undefined
                           },
"leads_added":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"leads_by_numbers":
{ Args: { "p_phones": (string)[] }; Returns: Json
                           },
"leads_list":
{ Args: { "p"?: Json }; Returns: Json
                           },
"leads_next_call_counts":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"leads_said":
{ Args: { "p_words": string }; Returns: string[]
                           },
"level_courses_set":
{ Args: { "p_course_ids": (string)[],"p_level_id": string }; Returns: number
                           },
"list_views":
{ Args: { "p_list"?: string }; Returns: Json
                           },
"log_call":
{ Args: { "p_called_at"?: string,"p_channel"?: string,"p_device_call_id"?: string,"p_device_id"?: string,"p_direction"?: string,"p_duration_sec"?: number,"p_lead_id": string,"p_media"?: string,"p_notes"?: string,"p_outcome": string,"p_sim_label"?: string }; Returns: string
                           },
"log_double_call":
{ Args: { "p_kind": string,"p_lead_id": string,"p_minutes": number,"p_other_name": string }; Returns: undefined
                           },
"log_export":
{ Args: { "p_columns": (string)[],"p_device"?: string,"p_filters": Json,"p_row_count": number }; Returns: undefined
                           },
"log_lead_share":
{ Args: { "p_fields"?: (string)[],"p_ids": (string)[],"p_to_user"?: string }; Returns: number
                           },
"log_template_sent":
{ Args: { "p_at"?: string,"p_channel": string,"p_edited"?: boolean,"p_lead_id": string,"p_template_id": string }; Returns: string
                           },
"log_wa_open":
{ Args: { "p_client_id": string,"p_edited"?: boolean,"p_lead": string,"p_opened_at"?: string,"p_source": string,"p_template"?: string,"p_with_text"?: boolean }; Returns: string
                           },
"lookup_delete":
{ Args: { "p_id": string,"p_table": string }; Returns: undefined
                           },
"lookup_save":
{ Args: { "p_id": string,"p_row": Json,"p_table": string }; Returns: string
                           },
"lotteries_list":
{ Args: { "p_year_id"?: string }; Returns: Json
                           },
"lottery_close":
{ Args: { "p_id": string }; Returns: undefined
                           },
"lottery_draw":
{ Args: { "p_id": string,"p_reason"?: string }; Returns: Json
                           },
"lottery_entries_add":
{ Args: { "p_id": string,"p_rows": Json }; Returns: number
                           },
"lottery_entry_remove":
{ Args: { "p_entry_id": string }; Returns: undefined
                           },
"lottery_entry_set":
{ Args: { "p_entry_id": string,"p_note"?: string,"p_result": string }; Returns: undefined
                           },
"lottery_get":
{ Args: { "p_id": string }; Returns: Json
                           },
"lottery_import":
{ Args: { "p": Json,"p_dry"?: boolean,"p_id": string }; Returns: Json
                           },
"lottery_publish":
{ Args: { "p_id": string }; Returns: string
                           },
"lottery_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"lottery_verify":
{ Args: { "p_draw_id": string }; Returns: Json
                           },
"make_recovery_codes":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"mark_admitted":
{ Args: { "p_admitted_at"?: string,"p_batch_id"?: string,"p_course_id": string,"p_custom"?: Json,"p_lead_id": string,"p_note"?: string,"p_section_id"?: string,"p_student_ref"?: string }; Returns: Json
                           },
"mark_invitation_sent":
{ Args: { "p_id": string }; Returns: Json
                           },
"mark_lost":
{ Args: { "p_competitor_id"?: string,"p_competitor_text"?: string,"p_lead_id": string,"p_note"?: string,"p_reason_id": string,"p_revive_at"?: string,"p_sub_reason_id"?: string }; Returns: undefined
                           },
"mark_notifications_read":
{ Args: { "p_ids"?: (string)[] }; Returns: number
                           },
"mark_seen":
{ Args: { "p_key": string }; Returns: undefined
                           },
"mark_tour_seen":
{ Args: { "p_key": string,"p_version": number }; Returns: undefined
                           },
"media_worker_claim":
{ Args: { "p_has_key": boolean }; Returns: Json
                           },
"media_worker_done":
{ Args: { "p_again"?: boolean,"p_error"?: string,"p_id": string,"p_seconds"?: number,"p_segments"?: Json,"p_text": string }; Returns: undefined
                           },
"media_worker_trashed":
{ Args: { "p_paths": (string)[] }; Returns: undefined
                           },
"member_scope_save":
{ Args: { "p_branch_ids": (string)[],"p_department_ids": (string)[],"p_user_id": string }; Returns: Json
                           },
"member_update":
{ Args: { "p_active"?: boolean,"p_role_key"?: string,"p_user_id": string }; Returns: undefined
                           },
"members_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"merge_leads":
{ Args: { "p_fields"?: Json,"p_main": string,"p_others": (string)[] }; Returns: string
                           },
"merge_preview":
{ Args: { "p_main": string,"p_others": (string)[] }; Returns: Json
                           },
"merit_preview":
{ Args: { "p_cut_off": number,"p_seats": number,"p_test_id": string,"p_waitlist"?: number }; Returns: Json
                           },
"merit_publish":
{ Args: { "p": Json,"p_reason"?: string,"p_test_id": string }; Returns: string
                           },
"merit_unpublish":
{ Args: { "p_reason": string,"p_test_id": string }; Returns: undefined
                           },
"messaging_rules":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"messaging_rules_save":
{ Args: { "p": Json,"p_version": number }; Returns: Json
                           },
"mfa_methods":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"mfa_satisfied":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"mfa_send_code":
{ Args: { "p_method": string }; Returns: Json
                           },
"mfa_turned_off":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"mfa_verify_code":
{ Args: { "p_code": string }; Returns: Json
                           },
"module_on":
{ Args: { "p_key": string }; Returns: boolean
                           },
"move_lead_stage":
{ Args: { "p_due_at"?: string,"p_lead_id": string,"p_note"?: string,"p_override"?: boolean,"p_stage_id": string }; Returns: Json
                           },
"my_announcements":
{ Args: { "p_app_version"?: string }; Returns: Json
                           },
"my_branches":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"my_feature_flags":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_handovers":
{ Args: { "p_lead"?: string,"p_role"?: string,"p_status"?: string }; Returns: Json
                           },
"my_institutions":
{ Args: Record<PropertyKey, never>; Returns: {
              "institution_id": string,"is_current": boolean,"name": string,"name_bn": string,"role_key": string,"slug": string,"status": string
            }[]
                           },
"my_lead_directory":
{ Args: { "p_ids"?: (string)[] }; Returns: Json
                           },
"my_notifications":
{ Args: { "p_before"?: string,"p_limit"?: number }; Returns: {
              "body": string,
"claimed_at": string | null,
"created_at": string,
"data": NonNullable<Json>,
"dedupe": string | null,
"deliver_after": string,
"delivered_at": string | null,
"fcm_message_id": string | null,
"id": string,
"institution_id": string,
"kind": string,
"push_attempts": number,
"push_status": string,
"read_at": string | null,
"sent_at": string | null,
"title": string,
"urgent": boolean,
"user_id": string
            }[]
                          SetofOptions: {
        from: "*"
        to: "notifications"
        isOneToOne: false
        isSetofReturn: true
      } },
"my_open_nudge":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_profile":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_push_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_quiet_hours":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_security_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_sessions":
{ Args: Record<PropertyKey, never>; Returns: {
              "app_version": string | null,
"created_at": string,
"device_key": string | null,
"ip_prefix": string | null,
"label": string | null,
"last_seen_at": string,
"mfa_at": string | null,
"platform": string,
"revoke_reason": string | null,
"revoked_at": string | null,
"revoked_by": string | null,
"session_id": string,
"user_id": string
            }[]
                          SetofOptions: {
        from: "*"
        to: "user_sessions"
        isOneToOne: false
        isSetofReturn: true
      } },
"my_unread_counts":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"my_wa_today":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"no_contact_counts":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"normalize_bd_phone":
{ Args: { "p_text": string }; Returns: string
                           },
"normalize_wa_number":
{ Args: { "p_text": string }; Returns: string
                           },
"not_now_leads":
{ Args: { "p_by"?: string,"p_competitor_id"?: string,"p_from": string,"p_key"?: string,"p_reason_id"?: string,"p_to": string }; Returns: Json
                           },
"not_now_report":
{ Args: { "p_by"?: string,"p_from": string,"p_to": string }; Returns: Json
                           },
"nudge_seen":
{ Args: { "p_id": string }; Returns: undefined
                           },
"number_pattern_save":
{ Args: { "p": Json,"p_doc_type": string }; Returns: undefined
                           },
"number_patterns_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"number_preview":
{ Args: { "p": Json,"p_course_id"?: string,"p_doc_type": string }; Returns: Json
                           },
"office_calendar":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"onboarding_checklist":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"onboarding_finish":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"onboarding_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"onboarding_save_step":
{ Args: { "p_data": Json,"p_skip"?: boolean,"p_step": string }; Returns: Json
                           },
"optout_page":
{ Args: { "p_token": string }; Returns: Json
                           },
"optout_page_submit":
{ Args: { "p_all": boolean,"p_ip_hash"?: string,"p_token": string,"p_user_agent"?: string }; Returns: boolean
                           },
"optouts_export":
{ Args: { "p_channel"?: string }; Returns: Json
                           },
"optouts_list":
{ Args: { "p_before"?: string,"p_channel"?: string,"p_limit"?: number }; Returns: Json
                           },
"otp_login_check":
{ Args: { "p_code": string,"p_ip": string,"p_phone": string }; Returns: Json
                           },
"otp_login_ready":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"otp_login_start":
{ Args: { "p_ip": string,"p_phone": string }; Returns: Json
                           },
"own_fields_match":
{ Args: { "p_custom": Json,"p_picks": Json }; Returns: boolean
                           },
"paper_file_ok":
{ Args: { "p_name": string }; Returns: boolean
                           },
"paper_file_review":
{ Args: { "p_accept": boolean,"p_id": string,"p_reason"?: string }; Returns: Json
                           },
"paper_place_suggestions":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"password_changed":
{ Args: { "p_sign_out_others"?: boolean }; Returns: number
                           },
"password_check":
{ Args: { "p_password": string }; Returns: Json
                           },
"payment_fields":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"payment_link_cancel":
{ Args: { "p_id": string }; Returns: undefined
                           },
"payment_link_create":
{ Args: { "p_amount"?: number,"p_head"?: string,"p_lead_id": string }; Returns: Json
                           },
"payment_link_public":
{ Args: { "p_token": string }; Returns: Json
                           },
"payment_receipt":
{ Args: { "p_id": string }; Returns: Json
                           },
"pipeline_counts":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"plan_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"plan_visit":
{ Args: { "p_at": string,"p_lead_id": string,"p_note"?: string }; Returns: Json
                           },
"platform_account_deletion_decide":
{ Args: { "p_delete": boolean,"p_id": string,"p_note"?: string }; Returns: undefined
                           },
"platform_account_deletions":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_admin_remove":
{ Args: { "p_user": string }; Returns: undefined
                           },
"platform_admin_set":
{ Args: { "p_email": string,"p_name"?: string,"p_role": string }; Returns: string
                           },
"platform_admins_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_announcement_audience":
{ Args: { "p_audience": Json }; Returns: Json
                           },
"platform_announcement_end":
{ Args: { "p_id": string }; Returns: undefined
                           },
"platform_announcement_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"platform_announcements":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_audit_list":
{ Args: { "p_action"?: string,"p_actor"?: string,"p_before"?: number,"p_from"?: string,"p_institution"?: string,"p_limit"?: number,"p_to"?: string }; Returns: Json
                           },
"platform_billing_adjust":
{ Args: { "p_days": number,"p_institution": string,"p_invoice"?: string,"p_kind": string,"p_reason": string }; Returns: Json
                           },
"platform_billing_confirm":
{ Args: { "p_invoice": string,"p_reason": string,"p_reference": string }; Returns: undefined
                           },
"platform_break_glass":
{ Args: { "p_access": string,"p_institution": string,"p_reason": string }; Returns: string
                           },
"platform_break_glass_set":
{ Args: { "p_on": boolean,"p_reason": string }; Returns: undefined
                           },
"platform_break_glass_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_coupon_save":
{ Args: { "p": Json }; Returns: string
                           },
"platform_coupons":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_create_institution":
{ Args: { "p_name": string,"p_name_bn"?: string,"p_owner_email": string,"p_owner_name"?: string,"p_slug": string }; Returns: Json
                           },
"platform_credit_adjust":
{ Args: { "p_delta": number,"p_institution": string,"p_kind": string,"p_reason": string }; Returns: number
                           },
"platform_credit_pack_save":
{ Args: { "p": Json }; Returns: string
                           },
"platform_credit_packs":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_dashboard":
{ Args: { "p_days"?: number }; Returns: Json
                           },
"platform_delete_decide":
{ Args: { "p_approve": boolean,"p_note"?: string,"p_request": string }; Returns: Json
                           },
"platform_delete_request":
{ Args: { "p_institution": string,"p_name_confirm": string,"p_reason": string }; Returns: Json
                           },
"platform_delete_requests":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_flag_person_add":
{ Args: { "p_institution": string,"p_key": string,"p_member"?: string,"p_reason"?: string,"p_role"?: string }; Returns: undefined
                           },
"platform_flag_person_remove":
{ Args: { "p_id": string,"p_reason": string }; Returns: undefined
                           },
"platform_flag_save":
{ Args: { "p_description": string,"p_key": string,"p_killed": boolean,"p_percent": number,"p_reason": string,"p_state": string }; Returns: undefined
                           },
"platform_flag_target":
{ Args: { "p_enabled": boolean,"p_institution": string,"p_key": string,"p_reason": string }; Returns: undefined
                           },
"platform_flags":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_gateway_events":
{ Args: { "p_ref": string }; Returns: Json
                           },
"platform_gateway_refund":
{ Args: { "p_amount": number,"p_payment": string,"p_reason": string }; Returns: string
                           },
"platform_gateway_refund_resolve":
{ Args: { "p_id": string,"p_reason": string,"p_reference": string,"p_went": boolean }; Returns: string
                           },
"platform_help_feedback":
{ Args: { "p_article_key": string }; Returns: Json
                           },
"platform_help_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_help_save":
{ Args: { "p_kind": string,"p_row": Json }; Returns: undefined
                           },
"platform_institution_credits":
{ Args: { "p_institution": string }; Returns: Json
                           },
"platform_institution_detail":
{ Args: { "p_id": string }; Returns: Json
                           },
"platform_institution_overview":
{ Args: { "p_institution": string }; Returns: Json
                           },
"platform_institution_usage":
{ Args: { "p_institution": string }; Returns: Json
                           },
"platform_institutions_list":
{ Args: { "p"?: Json }; Returns: Json
                           },
"platform_invoice_discount":
{ Args: { "p_amount": number,"p_invoice": string,"p_reason": string }; Returns: Json
                           },
"platform_invoice_write_off":
{ Args: { "p_invoice": string,"p_reason": string }; Returns: string
                           },
"platform_invoices":
{ Args: { "p_institution"?: string,"p_status"?: string }; Returns: Json
                           },
"platform_list_institutions":
{ Args: { "p_search"?: string,"p_status"?: string }; Returns: {
              "account_owner_email": string,"active_members": number,"created_at": string,"id": string,"name": string,"pending_invites": number,"slug": string,"status": string
            }[]
                           },
"platform_mail_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"platform_mail_done":
{ Args: { "p_error"?: string,"p_id": number,"p_retry"?: boolean }; Returns: undefined
                           },
"platform_note_add":
{ Args: { "p_body": string,"p_institution": string }; Returns: string
                           },
"platform_pack_apply":
{ Args: { "p_institution": string,"p_overwrite": boolean,"p_pack": string,"p_parts"?: (string)[],"p_reason": string }; Returns: Json
                           },
"platform_pack_delete":
{ Args: { "p_pack": string }; Returns: undefined
                           },
"platform_pack_preview":
{ Args: { "p_institution": string,"p_pack": string }; Returns: Json
                           },
"platform_pack_save":
{ Args: { "p_institution": string,"p_name": string,"p_note"?: string }; Returns: Json
                           },
"platform_packs_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_payment_refund":
{ Args: { "p_amount": number,"p_payment": string,"p_reason": string,"p_reference"?: string }; Returns: string
                           },
"platform_plan_credits":
{ Args: { "p_ai": number,"p_key": string,"p_sms": number }; Returns: undefined
                           },
"platform_plan_save":
{ Args: { "p_key": string,"p_limits": Json,"p_modules": (string)[],"p_name_bn": string,"p_name_en": string,"p_price_monthly": number,"p_price_yearly": number,"p_public": boolean }; Returns: Json
                           },
"platform_plans":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_restore_institution":
{ Args: { "p_id": string,"p_reason": string }; Returns: undefined
                           },
"platform_revenue":
{ Args: { "p_days"?: number }; Returns: Json
                           },
"platform_service_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_service_save":
{ Args: { "p": Json,"p_reason": string }; Returns: undefined
                           },
"platform_set_config":
{ Args: { "p_key": string,"p_value": Json }; Returns: undefined
                           },
"platform_set_plan":
{ Args: { "p_institution": string,"p_period": string,"p_plan_key": string,"p_reason": string,"p_renews_at"?: string }; Returns: Json
                           },
"platform_set_suspended":
{ Args: { "p_id": string,"p_reason": string,"p_suspended": boolean }; Returns: string
                           },
"platform_settings":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_settings_save":
{ Args: { "p": Json,"p_reason": string }; Returns: number
                           },
"platform_support_config":
{ Args: { "p_institution": string }; Returns: Json
                           },
"platform_support_fix":
{ Args: { "p_institution": string,"p_part": string,"p_reason": string,"p_rows": Json }; Returns: Json
                           },
"platform_support_request":
{ Args: { "p_access"?: string,"p_hours"?: number,"p_institution": string,"p_purpose": string,"p_role"?: string,"p_topic"?: string }; Returns: string
                           },
"platform_support_unread":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"platform_whoami":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"practice_enter":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"practice_progress_of":
{ Args: { "p_user_id"?: string }; Returns: Json
                           },
"practice_reset":
{ Args: { "p_scope"?: string }; Returns: undefined
                           },
"practice_seed_mine":
{ Args: { "p_fresh"?: boolean }; Returns: number
                           },
"practice_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"preview_student_ref":
{ Args: { "p_batch_id"?: string,"p_course_id": string,"p_section_id"?: string }; Returns: Json
                           },
"public_event_info":
{ Args: { "p_code": string }; Returns: Json
                           },
"public_event_register":
{ Args: { "p": Json,"p_code": string,"p_honeypot"?: string }; Returns: Json
                           },
"public_feedback_info":
{ Args: { "p_token": string }; Returns: Json
                           },
"public_feedback_submit":
{ Args: { "p_comment"?: string,"p_contact_ok"?: boolean,"p_rating": number,"p_token": string }; Returns: Json
                           },
"public_form_info":
{ Args: { "p_form_key": string,"p_ref"?: string,"p_slug": string }; Returns: Json
                           },
"public_refer_open":
{ Args: { "p_code": string,"p_slug": string }; Returns: undefined
                           },
"public_resend_code":
{ Args: { "p_verification_id": string }; Returns: Json
                           },
"public_results":
{ Args: { "p_token": string }; Returns: Json
                           },
"public_submit":
{ Args: { "p_device_hash"?: string,"p_fields": Json,"p_form_token": string,"p_honeypot"?: string }; Returns: Json
                           },
"public_verify_code":
{ Args: { "p_code": string,"p_verification_id": string }; Returns: Json
                           },
"publish_consent_text":
{ Args: { "p_channels": (string)[],"p_form_key": string,"p_text_bn": string,"p_text_en": string }; Returns: number
                           },
"publish_form":
{ Args: { "p_expected_version": number,"p_form_key": string,"p_layout": Json,"p_level_id": string }; Returns: number
                           },
"push_ack":
{ Args: { "p_id": string }; Returns: undefined
                           },
"push_check_in":
{ Args: { "p_app_version"?: string,"p_channel_on": boolean,"p_device_id": string,"p_device_label"?: string,"p_permission": string,"p_token"?: string,"p_token_error"?: string,"p_version_code"?: number }; Returns: undefined
                           },
"push_claim_batch":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"push_health":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"push_report":
{ Args: { "p_results": Json }; Returns: number
                           },
"recalc_lead_scores":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"recent_contact":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"record_payment":
{ Args: { "p": Json,"p_lead_id": string }; Returns: Json
                           },
"record_refund":
{ Args: { "p": Json,"p_lead_id": string }; Returns: Json
                           },
"referral_add":
{ Args: { "p": Json,"p_referrer_id": string }; Returns: Json
                           },
"referral_credit":
{ Args: { "p_id": string,"p_replace"?: boolean }; Returns: Json
                           },
"referral_import":
{ Args: { "p_assign_to"?: string,"p_course_ids": (string)[],"p_id": string }; Returns: string
                           },
"referral_inbox":
{ Args: { "p_offset"?: number,"p_tab"?: string }; Returns: Json
                           },
"referral_link_make":
{ Args: { "p": Json,"p_referrer": string }; Returns: Json
                           },
"referral_links_of":
{ Args: { "p_referrer": string }; Returns: Json
                           },
"referral_reject":
{ Args: { "p_id": string,"p_reason": string,"p_undo"?: boolean }; Returns: undefined
                           },
"referral_reward_set":
{ Args: { "p_id": string,"p_method"?: string,"p_note"?: string,"p_status": string }; Returns: undefined
                           },
"referrals_access":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"referrer_delete":
{ Args: { "p_ids": (string)[],"p_restore"?: boolean }; Returns: number
                           },
"referrer_duplicates":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"referrer_get":
{ Args: { "p_id": string }; Returns: Json
                           },
"referrer_merge":
{ Args: { "p_drop": string,"p_keep": string }; Returns: undefined
                           },
"referrer_note":
{ Args: { "p_body": string,"p_id": string }; Returns: undefined
                           },
"referrer_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"referrer_thanks":
{ Args: { "p_lead": string,"p_mark"?: boolean,"p_referrer": string }; Returns: Json
                           },
"referrers_find":
{ Args: { "p_q": string }; Returns: Json
                           },
"referrers_from_admitted":
{ Args: { "p_course_id"?: string,"p_preview"?: boolean,"p_year_id": string }; Returns: Json
                           },
"referrers_import":
{ Args: { "p_course_id"?: string,"p_rows": Json,"p_update"?: boolean }; Returns: Json
                           },
"referrers_list":
{ Args: { "p"?: Json }; Returns: Json
                           },
"referrers_top":
{ Args: { "p_from"?: string,"p_limit"?: number,"p_to"?: string }; Returns: Json
                           },
"reopen_lead":
{ Args: { "p_lead_id": string,"p_note"?: string,"p_stage_id"?: string }; Returns: undefined
                           },
"report_app_session":
{ Args: { "p_app_version"?: string,"p_device_key": string,"p_label": string,"p_platform"?: string }; Returns: Json
                           },
"report_app_time":
{ Args: { "p": Json }; Returns: Json
                           },
"report_crash":
{ Args: { "p_location"?: string,"p_message": string,"p_name": string,"p_screen"?: string,"p_stack": string,"p_version"?: string }; Returns: string
                           },
"report_not_me":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"report_schedule_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"report_schedule_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"report_schedules_list":
{ Args: { "p_report_id"?: string }; Returns: Json
                           },
"report_sync_status":
{ Args: { "p_device_id": string,"p_status": Json }; Returns: undefined
                           },
"reports_cfg":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"reports_team_view":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"request_account_deletion":
{ Args: { "p_contact": string,"p_name": string,"p_note"?: string }; Returns: boolean
                           },
"request_closing":
{ Args: { "p_name_confirm": string,"p_now"?: boolean }; Returns: Json
                           },
"request_concession":
{ Args: { "p_neg_id": string,"p_note"?: string,"p_type_id": string }; Returns: Json
                           },
"request_discount":
{ Args: { "p": Json,"p_neg_id": string }; Returns: Json
                           },
"reset_member_two_step":
{ Args: { "p_sign_out"?: boolean,"p_user_id": string }; Returns: undefined
                           },
"reset_terms":
{ Args: { "p_keys"?: (string)[] }; Returns: number
                           },
"restore_deleted":
{ Args: { "p_activity_id": number }; Returns: undefined
                           },
"restore_leads":
{ Args: { "p_ids": (string)[] }; Returns: Json
                           },
"revoke_invitation":
{ Args: { "p_id": string }; Returns: undefined
                           },
"revoke_my_sessions":
{ Args: { "p_session_id"?: string }; Returns: number
                           },
"roles_overview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"rule_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"rule_get":
{ Args: { "p_id": string }; Returns: Json
                           },
"rule_options":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"rule_runs":
{ Args: { "p_id": string,"p_status"?: string }; Returns: Json
                           },
"rule_save":
{ Args: { "p": Json,"p_id": string,"p_version"?: number }; Returns: Json
                           },
"rule_set_status":
{ Args: { "p_id": string,"p_on": boolean }; Returns: Json
                           },
"rule_test":
{ Args: { "p": Json,"p_lead": string }; Returns: Json
                           },
"rules_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"sandbox_promote":
{ Args: { "p_parts": (string)[] }; Returns: Json
                           },
"sandbox_promote_preview":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"save_field":
{ Args: { "p_config"?: Json,"p_entity": string,"p_flags"?: Json,"p_id"?: string,"p_key": string,"p_label_bn": string,"p_label_en": string,"p_type": string }; Returns: string
                           },
"save_numbers_as_leads":
{ Args: { "p_batch_id": string,"p_options"?: Json,"p_rows": Json }; Returns: Json
                           },
"save_phone_call":
{ Args: { "p_called_at": string,"p_device_call_id": string,"p_device_id": string,"p_direction": string,"p_duration_sec": number,"p_lead_id": string,"p_notes": string,"p_outcome": string,"p_sim_label"?: string }; Returns: string
                           },
"save_role":
{ Args: { "p_acts_as": string,"p_description": string,"p_key": string,"p_name_bn": string,"p_name_en": string,"p_permissions": (string)[] }; Returns: Json
                           },
"saved_filter_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"saved_filter_save":
{ Args: { "p_filters": Json,"p_group"?: string,"p_id": string,"p_list"?: string,"p_name": string,"p_roles"?: (string)[],"p_shared"?: boolean,"p_sort"?: string }; Returns: string
                           },
"saved_report_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"saved_report_save":
{ Args: { "p_config": Json,"p_id": string,"p_name": string,"p_shared"?: boolean }; Returns: string
                           },
"saved_reports_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"schedule_follow_up":
{ Args: { "p_due_at": string,"p_lead_id": string,"p_note"?: string }; Returns: string
                           },
"score_preview":
{ Args: { "p_config": Json }; Returns: Json
                           },
"score_settings":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"scorecard":
{ Args: { "p_day"?: string }; Returns: Json
                           },
"search_clean":
{ Args: { "p_text": string }; Returns: string
                           },
"section_set_seats":
{ Args: { "p_id": string,"p_seats": number }; Returns: undefined
                           },
"self_book_slot":
{ Args: { "p_session": string,"p_slot": string,"p_token": string }; Returns: Json
                           },
"self_cancel_slot":
{ Args: { "p_session": string,"p_test": string,"p_token": string }; Returns: Json
                           },
"self_document":
{ Args: { "p_key": string,"p_session": string,"p_token": string }; Returns: Json
                           },
"self_file_remove":
{ Args: { "p_file": string,"p_session": string,"p_token": string }; Returns: Json
                           },
"self_form":
{ Args: { "p_session": string,"p_token": string }; Returns: Json
                           },
"self_form_reopen":
{ Args: { "p_lead": string }; Returns: undefined
                           },
"self_form_save":
{ Args: { "p_session": string,"p_submit": boolean,"p_token": string,"p_values": Json }; Returns: Json
                           },
"self_info":
{ Args: { "p_session"?: string,"p_token": string,"p_user_agent"?: string }; Returns: Json
                           },
"self_link_issue":
{ Args: { "p_lead": string }; Returns: Json
                           },
"self_link_revoke":
{ Args: { "p_lead": string }; Returns: undefined
                           },
"self_link_status":
{ Args: { "p_lead": string }; Returns: Json
                           },
"self_offer_answer":
{ Args: { "p_accept": boolean,"p_session": string,"p_text": string,"p_token": string }; Returns: Json
                           },
"self_pay_start":
{ Args: { "p_session": string,"p_token": string }; Returns: Json
                           },
"self_request_otp":
{ Args: { "p_target": string,"p_token": string }; Returns: Json
                           },
"self_sessions_end":
{ Args: { "p_lead": string }; Returns: number
                           },
"self_upload_begin":
{ Args: { "p_mime": string,"p_name": string,"p_paper": string,"p_session": string,"p_size": number,"p_token": string }; Returns: Json
                           },
"self_upload_done":
{ Args: { "p_id": string,"p_ok": boolean }; Returns: (string)[]
                           },
"self_upload_trashed":
{ Args: { "p_paths": (string)[] }; Returns: undefined
                           },
"self_verify_otp":
{ Args: { "p_code": string,"p_token": string,"p_user_agent"?: string }; Returns: Json
                           },
"send_sync_nudge":
{ Args: { "p_message"?: string,"p_user_ids": (string)[] }; Returns: Json
                           },
"send_test_push":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"set_admission_placement":
{ Args: { "p_batch_id": string,"p_course_id": string,"p_lead_id": string,"p_section_id"?: string }; Returns: Json
                           },
"set_call_sync_required":
{ Args: { "p_required": boolean,"p_user": string }; Returns: undefined
                           },
"set_college_receipt":
{ Args: { "p_id": string,"p_no": string }; Returns: undefined
                           },
"set_course_admission_fee":
{ Args: { "p_amount": number,"p_course_id": string }; Returns: undefined
                           },
"set_external_id":
{ Args: { "p_key": string,"p_lead_id": string,"p_value": string }; Returns: undefined
                           },
"set_final_fee":
{ Args: { "p_final": number,"p_lead_id": string,"p_reason": string }; Returns: Json
                           },
"set_lead_paper":
{ Args: { "p_lead_id": string,"p_paper_id": string,"p_row": Json }; Returns: Json
                           },
"set_lead_referrer":
{ Args: { "p_lead": string,"p_referrer": string }; Returns: undefined
                           },
"set_lead_year":
{ Args: { "p_lead_id": string,"p_year_id": string }; Returns: undefined
                           },
"set_list_design_all":
{ Args: { "p_design": string }; Returns: number
                           },
"set_module":
{ Args: { "p_enabled": boolean,"p_key": string }; Returns: Json
                           },
"set_my_language":
{ Args: { "p_date_style"?: string,"p_digits"?: string,"p_language": string }; Returns: undefined
                           },
"set_my_list_design":
{ Args: { "p_design": string }; Returns: undefined
                           },
"set_my_muted_notifications":
{ Args: { "p_kinds": (string)[] }; Returns: undefined
                           },
"set_my_photo":
{ Args: { "p_has": boolean }; Returns: string
                           },
"set_my_quiet_hours":
{ Args: { "p_end": string,"p_start": string }; Returns: Json
                           },
"set_paper_folder":
{ Args: { "p_kept_at": string,"p_lead_id": string }; Returns: undefined
                           },
"set_paper_returned":
{ Args: { "p_lead_id": string,"p_paper_id": string,"p_returned": boolean }; Returns: undefined
                           },
"set_pipeline_course":
{ Args: { "p_course_id": string,"p_lead_id": string }; Returns: undefined
                           },
"set_setting":
{ Args: { "p_expected_version": number,"p_key": string,"p_value": Json }; Returns: Json
                           },
"set_terms":
{ Args: { "p_items": Json }; Returns: number
                           },
"set_wa_open_result":
{ Args: { "p_away_sec"?: number,"p_ref": string,"p_result": string,"p_returned_at"?: string }; Returns: string
                           },
"share_people":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"sheet_add":
{ Args: { "p_direction": string,"p_url": string }; Returns: string
                           },
"sheet_columns_of":
{ Args: { "p_id": string }; Returns: (string)[]
                           },
"sheet_do":
{ Args: { "p_do": string,"p_id": string }; Returns: undefined
                           },
"sheet_done":
{ Args: { "p_count": number,"p_error"?: string,"p_id": string,"p_more"?: boolean,"p_waiting"?: number }; Returns: undefined
                           },
"sheet_opened":
{ Args: { "p_headers": Json,"p_id": string,"p_tab": string,"p_tabs": (string)[],"p_title": string }; Returns: undefined
                           },
"sheet_rows_in":
{ Args: { "p_headers": Json,"p_id": string,"p_rows": Json }; Returns: Json
                           },
"sheet_rows_out":
{ Args: { "p_id": string,"p_offset": number }; Returns: Json
                           },
"sheet_save":
{ Args: { "p": Json,"p_id": string }; Returns: undefined
                           },
"sheets_claim":
{ Args: { "p_email": string }; Returns: Json
                           },
"sheets_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"sign_out_member":
{ Args: { "p_user_id": string }; Returns: number
                           },
"slug_available":
{ Args: { "p_slug": string }; Returns: boolean
                           },
"sms_admin_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"sms_ai_ask":
{ Args: { "p": Json }; Returns: string
                           },
"sms_ai_can":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"sms_ai_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"sms_ai_group_ids":
{ Args: { "p_key": string,"p_skip"?: boolean }; Returns: (string)[]
                           },
"sms_ai_plan_ask":
{ Args: { "p": Json }; Returns: string
                           },
"sms_ai_plan_save":
{ Args: { "p_error"?: string,"p_id": string,"p_plan": Json }; Returns: undefined
                           },
"sms_ai_result":
{ Args: { "p_id": string }; Returns: Json
                           },
"sms_ai_save":
{ Args: { "p_drafts": Json,"p_error"?: string,"p_id": string }; Returns: undefined
                           },
"sms_balance_ask":
{ Args: { "p_force"?: boolean }; Returns: Json
                           },
"sms_balance_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"sms_batch_cancel":
{ Args: { "p_batch": string }; Returns: number
                           },
"sms_batch_detail":
{ Args: { "p_batch": string,"p_status"?: string }; Returns: Json
                           },
"sms_batch_lead_ids":
{ Args: { "p_batch": string,"p_got": boolean }; Returns: (string)[]
                           },
"sms_batch_retry":
{ Args: { "p_batch": string }; Returns: number
                           },
"sms_batches_list":
{ Args: { "p_before"?: string,"p_limit"?: number }; Returns: Json
                           },
"sms_can_send":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"sms_check_now":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"sms_delivery_report":
{ Args: { "p_phone"?: string,"p_ref": string,"p_status": string,"p_token": string }; Returns: boolean
                           },
"sms_parts":
{ Args: { "p_text": string }; Returns: number
                           },
"sms_platform_use":
{ Args: { "p_on": boolean }; Returns: undefined
                           },
"sms_provider_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"sms_provider_remove_key":
{ Args: { "p_id": string }; Returns: undefined
                           },
"sms_provider_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"sms_send_test":
{ Args: { "p_message": string,"p_phone": string,"p_sender": string }; Returns: Json
                           },
"sms_sender_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"sms_sender_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"sms_senders_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"sms_test_result":
{ Args: { "p_message": number }; Returns: Json
                           },
"solve_crash":
{ Args: { "p_id": string,"p_solved": boolean }; Returns: undefined
                           },
"staff_photos":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"staff_security":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"staff_sms_status":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"stage_check":
{ Args: { "p_lead_id": string,"p_stage_id": string }; Returns: Json
                           },
"stage_retire":
{ Args: { "p_course_id"?: string,"p_stage_id": string,"p_to_stage_id"?: string }; Returns: number
                           },
"stage_use":
{ Args: { "p_course_id": string,"p_stage_id": string }; Returns: undefined
                           },
"star_lead":
{ Args: { "p_lead_id": string,"p_on": boolean }; Returns: undefined
                           },
"start_call_lock":
{ Args: { "p_channel"?: string,"p_force"?: boolean,"p_lead_id": string }; Returns: Json
                           },
"start_negotiation":
{ Args: { "p_course_id": string,"p_lead_id": string }; Returns: string
                           },
"structure_copy":
{ Args: { "p_fees"?: boolean,"p_from_branch": string,"p_preview"?: boolean,"p_seats"?: boolean,"p_to_branch": string }; Returns: Json
                           },
"structure_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"student_fields":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"student_fields_save":
{ Args: { "p_custom": Json,"p_lead_id": string }; Returns: undefined
                           },
"student_id_rule_save":
{ Args: { "p_level": string,"p_row": Json,"p_target": string }; Returns: undefined
                           },
"students_list":
{ Args: { "p"?: Json }; Returns: Json
                           },
"students_summary":
{ Args: { "p_year_id"?: string }; Returns: Json
                           },
"sup_ai_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"sup_ai_fail":
{ Args: { "p_error": string,"p_job_id": string,"p_retry"?: boolean }; Returns: undefined
                           },
"sup_ai_release":
{ Args: { "p_error"?: string,"p_job_id": string }; Returns: undefined
                           },
"sup_ai_save":
{ Args: { "p_answer": Json,"p_job_id": string,"p_model": string,"p_provider": string,"p_refs"?: Json }; Returns: undefined
                           },
"sup_can_see":
{ Args: { "p_user": string }; Returns: boolean
                           },
"sup_chat_claim":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"sup_chat_fail":
{ Args: { "p_error": string,"p_message": string,"p_retry"?: boolean }; Returns: undefined
                           },
"sup_chat_read":
{ Args: { "p_message": string,"p_reads": Json }; Returns: Json
                           },
"sup_chat_release":
{ Args: { "p_error"?: string,"p_message": string }; Returns: undefined
                           },
"sup_chat_save":
{ Args: { "p_answer": Json,"p_message": string,"p_model": string,"p_provider": string,"p_sources": Json }; Returns: undefined
                           },
"sup_is_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"sup_is_manager":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"supervisor_ask":
{ Args: { "p_question": string }; Returns: string
                           },
"supervisor_asks_list":
{ Args: { "p_limit"?: number }; Returns: Json
                           },
"supervisor_chat_act":
{ Args: { "p_index": number,"p_message": string,"p_yes": boolean }; Returns: Json
                           },
"supervisor_chat_edit":
{ Args: { "p_chat": string,"p_delete"?: boolean,"p_pinned"?: boolean,"p_title"?: string }; Returns: undefined
                           },
"supervisor_chat_get":
{ Args: { "p_chat": string }; Returns: Json
                           },
"supervisor_chat_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"supervisor_chat_send":
{ Args: { "p_chat": string,"p_text": string }; Returns: Json
                           },
"supervisor_check_now":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"supervisor_coach":
{ Args: { "p_make"?: boolean,"p_user": string }; Returns: Json
                           },
"supervisor_findings_list":
{ Args: { "p_scope"?: string,"p_severity"?: string,"p_snoozed"?: boolean,"p_user"?: string }; Returns: Json
                           },
"supervisor_forecast":
{ Args: { "p_month"?: string }; Returns: Json
                           },
"supervisor_home":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"supervisor_impact":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"supervisor_mark":
{ Args: { "p_days"?: number,"p_ids": (string)[],"p_status": string }; Returns: number
                           },
"supervisor_objections":
{ Args: { "p_days"?: number }; Returns: Json
                           },
"supervisor_reports_latest":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"supervisor_rule_stats":
{ Args: { "p_days"?: number }; Returns: Json
                           },
"supervisor_setting":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"supervisor_targets":
{ Args: { "p_month": string }; Returns: Json
                           },
"supervisor_targets_set":
{ Args: { "p_items": Json,"p_month": string }; Returns: undefined
                           },
"supervisor_tasks":
{ Args: { "p_limit"?: number,"p_user"?: string }; Returns: Json
                           },
"supervisor_team":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"supervisor_tip":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"support_banner":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"support_grant_answer":
{ Args: { "p_allow": boolean,"p_id": string }; Returns: Json
                           },
"support_grant_end":
{ Args: { "p_id": string }; Returns: undefined
                           },
"support_grants_list":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"support_mail_get":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"support_mail_set":
{ Args: { "p_on": boolean }; Returns: undefined
                           },
"switch_institution":
{ Args: { "p_institution_id": string }; Returns: Json
                           },
"sync_phone_calls":
{ Args: { "p_calls": Json,"p_device_id": string }; Returns: Json
                           },
"team_activity":
{ Args: { "p_from": string,"p_to": string }; Returns: Json
                           },
"team_archive":
{ Args: { "p_id": string }; Returns: undefined
                           },
"team_lost":
{ Args: { "p_from": string,"p_limit"?: number,"p_to": string }; Returns: Json
                           },
"team_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"teams_list":
{ Args: { "p_archived"?: boolean }; Returns: Json
                           },
"template_context":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"template_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"template_report":
{ Args: { "p_from": string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"template_save":
{ Args: { "p_id": string,"p_row": Json,"p_version"?: number }; Returns: string
                           },
"template_set_subject":
{ Args: { "p_id": string,"p_subject": string }; Returns: undefined
                           },
"templates_list":
{ Args: { "p_channel"?: string,"p_lead_id"?: string }; Returns: Json
                           },
"test_candidate_remove":
{ Args: { "p_lead_id": string,"p_test_id": string }; Returns: undefined
                           },
"test_candidates_add":
{ Args: { "p_lead_ids": (string)[],"p_test_id": string }; Returns: number
                           },
"test_get":
{ Args: { "p_id": string }; Returns: Json
                           },
"test_marks_save":
{ Args: { "p_reason"?: string,"p_rows": Json,"p_test_id": string }; Returns: number
                           },
"test_reminder_set":
{ Args: { "p_on": boolean,"p_test_id": string }; Returns: undefined
                           },
"test_save":
{ Args: { "p": Json,"p_id": string }; Returns: string
                           },
"test_slots_save":
{ Args: { "p": Json,"p_test_id": string }; Returns: undefined
                           },
"tests_list":
{ Args: { "p_year_id"?: string }; Returns: Json
                           },
"today_visits":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"touch_lead":
{ Args: { "p_lead_id": string }; Returns: undefined
                           },
"undo_import":
{ Args: { "p_batch_id": string }; Returns: Json
                           },
"unmerge_lead":
{ Args: { "p_merge_id": string }; Returns: undefined
                           },
"update_lead":
{ Args: { "p_changes": Json,"p_course_ids"?: (string)[],"p_id": string,"p_tag_ids"?: (string)[],"p_version": number }; Returns: Json
                           },
"update_my_profile":
{ Args: { "p_full_name": string,"p_phone": string,"p_whatsapp": string }; Returns: Json
                           },
"use_recovery_code":
{ Args: { "p_code": string }; Returns: Json
                           },
"user_activity_detail":
{ Args: { "p_from": string,"p_to": string,"p_user": string }; Returns: Json
                           },
"verify_document":
{ Args: { "p_token": string }; Returns: Json
                           },
"voice_note_add":
{ Args: { "p_call"?: string,"p_context": string,"p_duration": number,"p_id": string,"p_lead": string,"p_recorded_at"?: string,"p_size": number }; Returns: Json
                           },
"voice_note_delete":
{ Args: { "p_id": string,"p_restore"?: boolean }; Returns: undefined
                           },
"voice_notes_link":
{ Args: { "p_call": string,"p_ids": (string)[] }; Returns: number
                           },
"voice_transcript_retry":
{ Args: { "p_id": string }; Returns: undefined
                           },
"void_payment":
{ Args: { "p_id": string,"p_reason": string }; Returns: undefined
                           },
"wa_opens_report":
{ Args: { "p_from": string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"waitlist_add":
{ Args: { "p_batch_id"?: string,"p_course_id": string,"p_lead_id": string,"p_note"?: string }; Returns: Json
                           },
"waitlist_close":
{ Args: { "p_id": string,"p_note"?: string,"p_status": string }; Returns: undefined
                           },
"waitlist_list":
{ Args: { "p_course_id"?: string,"p_year_id"?: string }; Returns: Json
                           },
"web_access_info":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"web_allowed":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"webhook_delete":
{ Args: { "p_id": string }; Returns: undefined
                           },
"webhook_deliveries_list":
{ Args: { "p_id": string,"p_limit"?: number }; Returns: Json
                           },
"webhook_redeliver":
{ Args: { "p_delivery": string }; Returns: string
                           },
"webhook_rotate":
{ Args: { "p_id": string }; Returns: Json
                           },
"webhook_save":
{ Args: { "p_active"?: boolean,"p_events": (string)[],"p_id": string,"p_name": string,"p_url": string }; Returns: Json
                           },
"webhook_test":
{ Args: { "p_id": string }; Returns: string
                           },
"whats_new_for":
{ Args: { "p_version_code": number }; Returns: Json
                           },
"whats_new_list":
{ Args: { "p_version_code": number }; Returns: Json
                           },
"whatsapp_log":
{ Args: { "p_before"?: string,"p_from": string,"p_kind"?: string,"p_to": string }; Returns: Json
                           },
"whatsapp_report":
{ Args: { "p_from": string,"p_to": string,"p_user"?: string }; Returns: Json
                           },
"workflow_bulk":
{ Args: { "p_dry"?: boolean,"p_ids": (string)[],"p_step": string }; Returns: Json
                           },
"workflow_card":
{ Args: { "p_lead_id": string }; Returns: Json
                           },
"workflow_do":
{ Args: { "p_ids"?: Json,"p_lead_id": string,"p_note"?: string,"p_step": string }; Returns: Json
                           },
"workflow_presets":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"workflow_undo":
{ Args: { "p_lead_id": string,"p_reason": string,"p_step": string }; Returns: undefined
                           },
"workflow_use_preset":
{ Args: { "p_key": string }; Returns: undefined
                           },
"year_close":
{ Args: { "p": Json,"p_id": string }; Returns: Json
                           },
"year_close_preview":
{ Args: { "p_id": string }; Returns: Json
                           },
"year_close_undo":
{ Args: { "p_closure_id": string }; Returns: Json
                           },
"year_create_next":
{ Args: { "p": Json,"p_dry"?: boolean,"p_from": string }; Returns: Json
                           },
"year_level_move":
{ Args: { "p_dry"?: boolean,"p_id": string }; Returns: Json
                           },
"year_levels":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"year_open":
{ Args: { "p_id": string,"p_make_current"?: boolean }; Returns: Json
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Insert: infer I
    }
    ? I
    : never
  : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Update: infer U
    }
    ? U
    : never
  : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "public": {
          Enums: {
            
          }
        }
} as const
