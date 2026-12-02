
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "public": {
          Tables: {
            "app_settings": {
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
                    "account_owner_id": string | null,"created_at": string,"id": string,"is_practice": boolean,"name": string,"name_bn": string | null,"slug": string,"status": string,"time_zone": string,"updated_at": string,"web_enabled": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "account_owner_id"?: string | null,"created_at"?: string,"id"?: string,"is_practice"?: boolean,"name": string,"name_bn"?: string | null,"slug": string,"status"?: string,"time_zone"?: string,"updated_at"?: string,"web_enabled"?: boolean
                  }
                  Update: {
                    "account_owner_id"?: string | null,"created_at"?: string,"id"?: string,"is_practice"?: boolean,"name"?: string,"name_bn"?: string | null,"slug"?: string,"status"?: string,"time_zone"?: string,"updated_at"?: string,"web_enabled"?: boolean
                  }
                  Relationships: [
                    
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
                },"modules": {
                  Row: {
                    "default_on": boolean,"depends_on": (string)[],"is_core": boolean,"key": string,"name_bn": string,"name_en": string,"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "default_on"?: boolean,"depends_on"?: (string)[],"is_core"?: boolean,"key": string,"name_bn": string,"name_en": string,"sort"?: number
                  }
                  Update: {
                    "default_on"?: boolean,"depends_on"?: (string)[],"is_core"?: boolean,"key"?: string,"name_bn"?: string,"name_en"?: string,"sort"?: number
                  }
                  Relationships: [
                    
                  ]
                },"notification_kinds": {
                  Row: {
                    "group_key": string,"key": string,"module_key": string | null,"sort": number,"switchable": boolean,"title_bn": string,"title_en": string
                  }
                  ComputedFields: never
                  Insert: {
                    "group_key": string,"key": string,"module_key"?: string | null,"sort": number,"switchable"?: boolean,"title_bn": string,"title_en": string
                  }
                  Update: {
                    "group_key"?: string,"key"?: string,"module_key"?: string | null,"sort"?: number,"switchable"?: boolean,"title_bn"?: string,"title_en"?: string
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
                    "institution_id": string,"muted": (string)[],"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "institution_id": string,"muted"?: (string)[],"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "institution_id"?: string,"muted"?: (string)[],"updated_at"?: string,"user_id"?: string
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
                },"permissions": {
                  Row: {
                    "group_key": string,"key": string,"label_bn": string,"label_en": string,"owner_only": boolean,"platform_only": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "group_key": string,"key": string,"label_bn": string,"label_en": string,"owner_only"?: boolean,"platform_only"?: boolean
                  }
                  Update: {
                    "group_key"?: string,"key"?: string,"label_bn"?: string,"label_en"?: string,"owner_only"?: boolean,"platform_only"?: boolean
                  }
                  Relationships: [
                    
                  ]
                },"platform_admins": {
                  Row: {
                    "created_at": string,"full_name": string | null,"role": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"full_name"?: string | null,"role"?: string,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"full_name"?: string | null,"role"?: string,"user_id"?: string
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
                },"profiles": {
                  Row: {
                    "avatar_url": string | null,"created_at": string,"date_style": string | null,"digits": string | null,"email": string | null,"full_name": string | null,"id": string,"last_institution_id": string | null,"list_design": string,"must_change_password": boolean,"phone": string | null,"ui_language": string | null,"updated_at": string,"whatsapp_number": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "avatar_url"?: string | null,"created_at"?: string,"date_style"?: string | null,"digits"?: string | null,"email"?: string | null,"full_name"?: string | null,"id": string,"last_institution_id"?: string | null,"list_design"?: string,"must_change_password"?: boolean,"phone"?: string | null,"ui_language"?: string | null,"updated_at"?: string,"whatsapp_number"?: string | null
                  }
                  Update: {
                    "avatar_url"?: string | null,"created_at"?: string,"date_style"?: string | null,"digits"?: string | null,"email"?: string | null,"full_name"?: string | null,"id"?: string,"last_institution_id"?: string | null,"list_design"?: string,"must_change_password"?: boolean,"phone"?: string | null,"ui_language"?: string | null,"updated_at"?: string,"whatsapp_number"?: string | null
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
                }
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "accept_invitation":
{ Args: { "p_code"?: string,"p_token"?: string }; Returns: Json
                           },
"app_brand":
{ Args: { "p_institution_id": string }; Returns: Json
                           },
"app_version_policy":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"bd_mobile":
{ Args: { "p_text": string }; Returns: string
                           },
"bd_mobiles":
{ Args: { "p_text": string }; Returns: (string)[]
                           },
"boot_info":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"can_write":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"change_invitation_role":
{ Args: { "p_id": string,"p_role_key": string }; Returns: undefined
                           },
"create_invitation":
{ Args: { "p_expires_in_days"?: number,"p_language"?: string,"p_max_uses"?: number,"p_method": string,"p_name_hint"?: string,"p_role_key": string,"p_scope"?: Json,"p_target": string,"p_team_lead_id"?: string }; Returns: Json
                           },
"current_institution_id":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"current_role_key":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"forget_my_device":
{ Args: { "p_device_id": string }; Returns: undefined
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
"has_permission":
{ Args: { "p_perm": string }; Returns: boolean
                           },
"has_platform_permission":
{ Args: { "p_perm": string }; Returns: boolean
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
"mark_invitation_sent":
{ Args: { "p_id": string }; Returns: Json
                           },
"mark_notifications_read":
{ Args: { "p_ids"?: (string)[] }; Returns: number
                           },
"mark_seen":
{ Args: { "p_key": string }; Returns: undefined
                           },
"mfa_satisfied":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"module_on":
{ Args: { "p_key": string }; Returns: boolean
                           },
"my_institutions":
{ Args: Record<PropertyKey, never>; Returns: {
              "institution_id": string,"is_current": boolean,"name": string,"name_bn": string,"role_key": string,"slug": string,"status": string
            }[]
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
"my_unread_counts":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"platform_create_institution":
{ Args: { "p_name": string,"p_name_bn"?: string,"p_owner_email": string,"p_owner_name"?: string,"p_slug": string }; Returns: Json
                           },
"platform_institution_detail":
{ Args: { "p_id": string }; Returns: Json
                           },
"platform_list_institutions":
{ Args: { "p_search"?: string,"p_status"?: string }; Returns: {
              "account_owner_email": string,"active_members": number,"created_at": string,"id": string,"name": string,"pending_invites": number,"slug": string,"status": string
            }[]
                           },
"platform_set_config":
{ Args: { "p_key": string,"p_value": Json }; Returns: undefined
                           },
"platform_set_suspended":
{ Args: { "p_id": string,"p_reason": string,"p_suspended": boolean }; Returns: string
                           },
"platform_whoami":
{ Args: Record<PropertyKey, never>; Returns: Json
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
"push_report":
{ Args: { "p_results": Json }; Returns: number
                           },
"reset_terms":
{ Args: { "p_keys"?: (string)[] }; Returns: number
                           },
"revoke_invitation":
{ Args: { "p_id": string }; Returns: undefined
                           },
"send_test_push":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"set_module":
{ Args: { "p_enabled": boolean,"p_key": string }; Returns: Json
                           },
"set_my_language":
{ Args: { "p_date_style"?: string,"p_digits"?: string,"p_language": string }; Returns: undefined
                           },
"set_my_muted_notifications":
{ Args: { "p_kinds": (string)[] }; Returns: undefined
                           },
"set_setting":
{ Args: { "p_expected_version": number,"p_key": string,"p_value": Json }; Returns: Json
                           },
"set_terms":
{ Args: { "p_items": Json }; Returns: number
                           },
"switch_institution":
{ Args: { "p_institution_id": string }; Returns: Json
                           },
"whats_new_for":
{ Args: { "p_version_code": number }; Returns: Json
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
