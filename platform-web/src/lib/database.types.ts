[36;1m  exit 1[0m
[36;1mfi[0m
shell: /usr/bin/bash -e {0}
##[endgroup]
Warning: --local isn't needed (local is the default) and will be removed in v4
Target: local stack (127.0.0.1:54322)
Connecting to 127.0.0.1 54322
Generated TypeScript is unformatted. Format it with:
  npx oxfmt <generated-file.ts>
--- platform-web/src/lib/database.types.ts	2026-12-02 10:07:45.043750049 +0000
+++ /home/runner/work/_temp/database.types.ts	2026-12-02 10:08:52.066579252 +0000
@@ -51,6 +51,46 @@
       referencedColumns: ["id"]
     }
                   ]
+                },"blocked_contacts": {
+                  Row: {
+                    "added_by": string | null,"created_at": string,"expires_at": string | null,"id": string,"institution_id": string,"kind": string,"reason": string | null,"value_norm": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "added_by"?: string | null,"created_at"?: string,"expires_at"?: string | null,"id"?: string,"institution_id": string,"kind": string,"reason"?: string | null,"value_norm": string
+                  }
+                  Update: {
+                    "added_by"?: string | null,"created_at"?: string,"expires_at"?: string | null,"id"?: string,"institution_id"?: string,"kind"?: string,"reason"?: string | null,"value_norm"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "blocked_contacts_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"blocked_words": {
+                  Row: {
+                    "added_by": string | null,"created_at": string,"id": string,"institution_id": string,"match": string,"word": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "added_by"?: string | null,"created_at"?: string,"id"?: string,"institution_id": string,"match"?: string,"word": string
+                  }
+                  Update: {
+                    "added_by"?: string | null,"created_at"?: string,"id"?: string,"institution_id"?: string,"match"?: string,"word"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "blocked_words_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
                 },"branches": {
                   Row: {
                     "code": string | null,"created_at": string,"id": string,"institution_id": string,"is_active": boolean,"name": string,"updated_at": string
@@ -71,6 +111,20 @@
       referencedColumns: ["id"]
     }
                   ]
+                },"config_packs": {
+                  Row: {
+                    "checksum": string,"json": NonNullable<Json>,"name_bn": string,"name_en": string,"pack_id": string,"published_at": string,"version": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "checksum": string,"json": NonNullable<Json>,"name_bn": string,"name_en": string,"pack_id": string,"published_at"?: string,"version": string
+                  }
+                  Update: {
+                    "checksum"?: string,"json"?: NonNullable<Json>,"name_bn"?: string,"name_en"?: string,"pack_id"?: string,"published_at"?: string,"version"?: string
+                  }
+                  Relationships: [
+                    
+                  ]
                 },"config_versions": {
                   Row: {
                     "after": Json | null,"before": Json | null,"by_platform": boolean,"config_kind": string,"created_at": string,"created_by": string | null,"diff": Json | null,"id": string,"institution_id": string,"label": string | null,"object_key": string,"published_at": string | null,"published_by": string | null,"status": string,"version": number
@@ -91,6 +145,296 @@
       referencedColumns: ["id"]
     }
                   ]
+                },"consent_events": {
+                  Row: {
+                    "action": string,"applied": boolean,"by_user": string | null,"channel": string,"consent_text_version_id": string | null,"contact_point_id": string,"created_at": string,"id": number,"institution_id": string,"ip_hash": string | null,"method": string,"note": string | null,"source_ref": string | null,"user_agent_short": string | null
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "action": string,"applied"?: boolean,"by_user"?: string | null,"channel": string,"consent_text_version_id"?: string | null,"contact_point_id": string,"created_at"?: string,"id"?: never,"institution_id": string,"ip_hash"?: string | null,"method": string,"note"?: string | null,"source_ref"?: string | null,"user_agent_short"?: string | null
+                  }
+                  Update: {
+                    "action"?: string,"applied"?: boolean,"by_user"?: string | null,"channel"?: string,"consent_text_version_id"?: string | null,"contact_point_id"?: string,"created_at"?: string,"id"?: never,"institution_id"?: string,"ip_hash"?: string | null,"method"?: string,"note"?: string | null,"source_ref"?: string | null,"user_agent_short"?: string | null
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "consent_events_consent_text_version_id_fkey"
+      columns: ["consent_text_version_id"]
+isOneToOne: false
+      referencedRelation: "consent_texts"
+      referencedColumns: ["id"]
+    },{
+      foreignKeyName: "consent_events_contact_point_id_fkey"
+      columns: ["contact_point_id"]
+isOneToOne: false
+      referencedRelation: "contact_points"
+      referencedColumns: ["id"]
+    },{
+      foreignKeyName: "consent_events_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"consent_texts": {
+                  Row: {
+                    "channels": (string)[],"form_key": string,"id": string,"institution_id": string,"published_at": string,"text_bn": string,"text_en": string,"version": number
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "channels"?: (string)[],"form_key": string,"id"?: string,"institution_id": string,"published_at"?: string,"text_bn": string,"text_en": string,"version": number
+                  }
+                  Update: {
+                    "channels"?: (string)[],"form_key"?: string,"id"?: string,"institution_id"?: string,"published_at"?: string,"text_bn"?: string,"text_en"?: string,"version"?: number
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "consent_texts_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"contact_consent": {
+                  Row: {
+                    "channel": string,"contact_point_id": string,"institution_id": string,"last_event_id": number | null,"last_method": string | null,"status": string,"updated_at": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "channel": string,"contact_point_id": string,"institution_id": string,"last_event_id"?: number | null,"last_method"?: string | null,"status"?: string,"updated_at"?: string
+                  }
+                  Update: {
+                    "channel"?: string,"contact_point_id"?: string,"institution_id"?: string,"last_event_id"?: number | null,"last_method"?: string | null,"status"?: string,"updated_at"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "contact_consent_contact_point_id_fkey"
+      columns: ["contact_point_id"]
+isOneToOne: false
+      referencedRelation: "contact_points"
+      referencedColumns: ["id"]
+    },{
+      foreignKeyName: "contact_consent_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"contact_points": {
+                  Row: {
+                    "created_at": string,"id": string,"institution_id": string,"kind": string,"optout_token": string,"value_hash": string,"value_norm": string | null
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "created_at"?: string,"id"?: string,"institution_id": string,"kind": string,"optout_token"?: string,"value_hash": string,"value_norm"?: string | null
+                  }
+                  Update: {
+                    "created_at"?: string,"id"?: string,"institution_id"?: string,"kind"?: string,"optout_token"?: string,"value_hash"?: string,"value_norm"?: string | null
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "contact_points_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"custom_field_defs": {
+                  Row: {
+                    "applies_to": Json | null,"archived_at": string | null,"config": NonNullable<Json>,"created_at": string,"created_by": string | null,"entity": string,"help_bn": string | null,"help_en": string | null,"id": string,"institution_id": string,"is_searchable": boolean,"is_sensitive": boolean,"is_unique": boolean,"key": string,"label_bn": string,"label_en": string,"show_on_card": boolean,"sort": number,"type": string,"updated_at": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "applies_to"?: Json | null,"archived_at"?: string | null,"config"?: NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"entity": string,"help_bn"?: string | null,"help_en"?: string | null,"id"?: string,"institution_id": string,"is_searchable"?: boolean,"is_sensitive"?: boolean,"is_unique"?: boolean,"key": string,"label_bn": string,"label_en": string,"show_on_card"?: boolean,"sort"?: number,"type": string,"updated_at"?: string
+                  }
+                  Update: {
+                    "applies_to"?: Json | null,"archived_at"?: string | null,"config"?: NonNullable<Json>,"created_at"?: string,"created_by"?: string | null,"entity"?: string,"help_bn"?: string | null,"help_en"?: string | null,"id"?: string,"institution_id"?: string,"is_searchable"?: boolean,"is_sensitive"?: boolean,"is_unique"?: boolean,"key"?: string,"label_bn"?: string,"label_en"?: string,"show_on_card"?: boolean,"sort"?: number,"type"?: string,"updated_at"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "custom_field_defs_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"deletion_certificates": {
+                  Row: {
+                    "account_owner": Json | null,"deleted_institution_id": string,"finished_at": string,"id": string,"institution_name": string,"lifecycle": NonNullable<Json>,"manifest_sha256": string,"requested_by": string | null,"row_counts": NonNullable<Json>,"started_at": string,"storage_objects": number
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "account_owner"?: Json | null,"deleted_institution_id": string,"finished_at"?: string,"id"?: string,"institution_name": string,"lifecycle": NonNullable<Json>,"manifest_sha256": string,"requested_by"?: string | null,"row_counts": NonNullable<Json>,"started_at": string,"storage_objects"?: number
+                  }
+                  Update: {
+                    "account_owner"?: Json | null,"deleted_institution_id"?: string,"finished_at"?: string,"id"?: string,"institution_name"?: string,"lifecycle"?: NonNullable<Json>,"manifest_sha256"?: string,"requested_by"?: string | null,"row_counts"?: NonNullable<Json>,"started_at"?: string,"storage_objects"?: number
+                  }
+                  Relationships: [
+                    
+                  ]
+                },"disposable_email_domains": {
+                  Row: {
+                    "domain": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "domain": string
+                  }
+                  Update: {
+                    "domain"?: string
+                  }
+                  Relationships: [
+                    
+                  ]
+                },"export_jobs": {
+                  Row: {
+                    "created_at": string,"download_count": number,"error": string | null,"expires_at": string | null,"format": string,"id": string,"institution_id": string,"parts": NonNullable<Json>,"progress": number,"ready_at": string | null,"requested_by": string,"row_counts": NonNullable<Json>,"scope": NonNullable<Json>,"started_at": string | null,"status": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "created_at"?: string,"download_count"?: number,"error"?: string | null,"expires_at"?: string | null,"format"?: string,"id"?: string,"institution_id": string,"parts"?: NonNullable<Json>,"progress"?: number,"ready_at"?: string | null,"requested_by": string,"row_counts"?: NonNullable<Json>,"scope"?: NonNullable<Json>,"started_at"?: string | null,"status"?: string
+                  }
+                  Update: {
+                    "created_at"?: string,"download_count"?: number,"error"?: string | null,"expires_at"?: string | null,"format"?: string,"id"?: string,"institution_id"?: string,"parts"?: NonNullable<Json>,"progress"?: number,"ready_at"?: string | null,"requested_by"?: string,"row_counts"?: NonNullable<Json>,"scope"?: NonNullable<Json>,"started_at"?: string | null,"status"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "export_jobs_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"form_layouts": {
+                  Row: {
+                    "form_key": string,"id": string,"institution_id": string,"layout": NonNullable<Json>,"level_id": string | null,"status": string,"updated_at": string,"updated_by": string | null,"version": number
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "form_key": string,"id"?: string,"institution_id": string,"layout": NonNullable<Json>,"level_id"?: string | null,"status"?: string,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
+                  }
+                  Update: {
+                    "form_key"?: string,"id"?: string,"institution_id"?: string,"layout"?: NonNullable<Json>,"level_id"?: string | null,"status"?: string,"updated_at"?: string,"updated_by"?: string | null,"version"?: number
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "form_layouts_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    },{
+      foreignKeyName: "form_layouts_level_id_fkey"
+      columns: ["level_id"]
+isOneToOne: false
+      referencedRelation: "institution_levels"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"form_verifications": {
+                  Row: {
+                    "code_hash": string,"created_at": string,"entry_id": string,"expires_at": string,"id": string,"institution_id": string,"ledger_id": number | null,"phone_norm": string,"sent_count": number,"tries": number
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "code_hash": string,"created_at"?: string,"entry_id": string,"expires_at": string,"id"?: string,"institution_id": string,"ledger_id"?: number | null,"phone_norm": string,"sent_count"?: number,"tries"?: number
+                  }
+                  Update: {
+                    "code_hash"?: string,"created_at"?: string,"entry_id"?: string,"expires_at"?: string,"id"?: string,"institution_id"?: string,"ledger_id"?: number | null,"phone_norm"?: string,"sent_count"?: number,"tries"?: number
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "form_verifications_entry_id_fkey"
+      columns: ["entry_id"]
+isOneToOne: false
+      referencedRelation: "public_form_entries"
+      referencedColumns: ["id"]
+    },{
+      foreignKeyName: "form_verifications_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"inbound_channels": {
+                  Row: {
+                    "channel": string,"created_at": string,"institution_id": string,"last_received_at": string | null,"token": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "channel": string,"created_at"?: string,"institution_id": string,"last_received_at"?: string | null,"token"?: string
+                  }
+                  Update: {
+                    "channel"?: string,"created_at"?: string,"institution_id"?: string,"last_received_at"?: string | null,"token"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "inbound_channels_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"inbound_messages": {
+                  Row: {
+                    "body": string,"channel": string,"from_point_id": string | null,"id": string,"institution_id": string,"lead_id": string | null,"matched_keyword": string | null,"provider_msg_id": string,"received_at": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "body": string,"channel": string,"from_point_id"?: string | null,"id"?: string,"institution_id": string,"lead_id"?: string | null,"matched_keyword"?: string | null,"provider_msg_id": string,"received_at"?: string
+                  }
+                  Update: {
+                    "body"?: string,"channel"?: string,"from_point_id"?: string | null,"id"?: string,"institution_id"?: string,"lead_id"?: string | null,"matched_keyword"?: string | null,"provider_msg_id"?: string,"received_at"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "inbound_messages_from_point_id_fkey"
+      columns: ["from_point_id"]
+isOneToOne: false
+      referencedRelation: "contact_points"
+      referencedColumns: ["id"]
+    },{
+      foreignKeyName: "inbound_messages_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"institution_levels": {
+                  Row: {
+                    "created_at": string,"id": string,"institution_id": string,"institution_type": string,"key": string,"name": string,"pack_applied_at": string | null,"pack_id": string | null,"pack_version": string | null,"sort": number
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "created_at"?: string,"id"?: string,"institution_id": string,"institution_type": string,"key": string,"name": string,"pack_applied_at"?: string | null,"pack_id"?: string | null,"pack_version"?: string | null,"sort"?: number
+                  }
+                  Update: {
+                    "created_at"?: string,"id"?: string,"institution_id"?: string,"institution_type"?: string,"key"?: string,"name"?: string,"pack_applied_at"?: string | null,"pack_id"?: string | null,"pack_version"?: string | null,"sort"?: number
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "institution_levels_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    },{
+      foreignKeyName: "institution_levels_pack_id_pack_version_fkey"
+      columns: ["pack_id","pack_version"]
+isOneToOne: false
+      referencedRelation: "config_packs"
+      referencedColumns: ["pack_id","version"]
+    }
+                  ]
                 },"institution_modules": {
                   Row: {
                     "changed_at": string,"changed_by": string | null,"enabled": boolean,"institution_id": string,"module_key": string,"plan_allowed": boolean
@@ -119,14 +463,14 @@
                   ]
                 },"institutions": {
                   Row: {
-                    "account_owner_id": string | null,"created_at": string,"id": string,"is_practice": boolean,"name": string,"name_bn": string | null,"slug": string,"status": string,"time_zone": string,"updated_at": string,"web_enabled": boolean
+                    "account_owner_id": string | null,"address": string | null,"closing_at": string | null,"created_at": string,"created_by": string | null,"district": string | null,"email": string | null,"id": string,"is_practice": boolean,"name": string,"name_bn": string | null,"onboarding_finished_at": string | null,"paid_until": string | null,"phone": string | null,"receipt_name": string | null,"slug": string,"status": string,"status_before_closing": string | null,"status_changed_at": string,"time_zone": string,"trial_ends_at": string | null,"updated_at": string,"web_enabled": boolean,"website": string | null
                   }
                   ComputedFields: never
                   Insert: {
-                    "account_owner_id"?: string | null,"created_at"?: string,"id"?: string,"is_practice"?: boolean,"name": string,"name_bn"?: string | null,"slug": string,"status"?: string,"time_zone"?: string,"updated_at"?: string,"web_enabled"?: boolean
+                    "account_owner_id"?: string | null,"address"?: string | null,"closing_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"district"?: string | null,"email"?: string | null,"id"?: string,"is_practice"?: boolean,"name": string,"name_bn"?: string | null,"onboarding_finished_at"?: string | null,"paid_until"?: string | null,"phone"?: string | null,"receipt_name"?: string | null,"slug": string,"status"?: string,"status_before_closing"?: string | null,"status_changed_at"?: string,"time_zone"?: string,"trial_ends_at"?: string | null,"updated_at"?: string,"web_enabled"?: boolean,"website"?: string | null
                   }
                   Update: {
-                    "account_owner_id"?: string | null,"created_at"?: string,"id"?: string,"is_practice"?: boolean,"name"?: string,"name_bn"?: string | null,"slug"?: string,"status"?: string,"time_zone"?: string,"updated_at"?: string,"web_enabled"?: boolean
+                    "account_owner_id"?: string | null,"address"?: string | null,"closing_at"?: string | null,"created_at"?: string,"created_by"?: string | null,"district"?: string | null,"email"?: string | null,"id"?: string,"is_practice"?: boolean,"name"?: string,"name_bn"?: string | null,"onboarding_finished_at"?: string | null,"paid_until"?: string | null,"phone"?: string | null,"receipt_name"?: string | null,"slug"?: string,"status"?: string,"status_before_closing"?: string | null,"status_changed_at"?: string,"time_zone"?: string,"trial_ends_at"?: string | null,"updated_at"?: string,"web_enabled"?: boolean,"website"?: string | null
                   }
                   Relationships: [
                     
@@ -171,6 +515,26 @@
                   Relationships: [
                     
                   ]
+                },"legal_acceptances": {
+                  Row: {
+                    "accepted_at": string,"document": string,"id": number,"target_institution_id": string | null,"user_id": string,"version": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "accepted_at"?: string,"document": string,"id"?: never,"target_institution_id"?: string | null,"user_id": string,"version": string
+                  }
+                  Update: {
+                    "accepted_at"?: string,"document"?: string,"id"?: never,"target_institution_id"?: string | null,"user_id"?: string,"version"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "legal_acceptances_target_institution_id_fkey"
+      columns: ["target_institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
                 },"memberships": {
                   Row: {
                     "call_sync_required": boolean,"created_at": string,"deactivated_at": string | null,"deactivated_by": string | null,"id": string,"institution_id": string,"invited_by": string | null,"joined_at": string | null,"leaderboard_hidden": boolean,"request_note": string | null,"requested_at": string | null,"role_key": string,"scope": Json | null,"status": string,"team_lead_id": string | null,"updated_at": string,"user_id": string
@@ -197,6 +561,60 @@
       referencedColumns: ["institution_id","key"]
     }
                   ]
+                },"message_ledger": {
+                  Row: {
+                    "channel": string,"class": string,"contact_point_id": string,"created_at": string,"id": number,"institution_id": string,"purpose": string | null,"send_at": string,"source": string,"source_ref": string | null,"status": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "channel": string,"class": string,"contact_point_id": string,"created_at"?: string,"id"?: never,"institution_id": string,"purpose"?: string | null,"send_at": string,"source": string,"source_ref"?: string | null,"status"?: string
+                  }
+                  Update: {
+                    "channel"?: string,"class"?: string,"contact_point_id"?: string,"created_at"?: string,"id"?: never,"institution_id"?: string,"purpose"?: string | null,"send_at"?: string,"source"?: string,"source_ref"?: string | null,"status"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "message_ledger_contact_point_id_fkey"
+      columns: ["contact_point_id"]
+isOneToOne: false
+      referencedRelation: "contact_points"
+      referencedColumns: ["id"]
+    },{
+      foreignKeyName: "message_ledger_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"mfa_recovery_codes": {
+                  Row: {
+                    "code_hash": string,"created_at": string,"used_at": string | null,"user_id": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "code_hash": string,"created_at"?: string,"used_at"?: string | null,"user_id": string
+                  }
+                  Update: {
+                    "code_hash"?: string,"created_at"?: string,"used_at"?: string | null,"user_id"?: string
+                  }
+                  Relationships: [
+                    
+                  ]
+                },"mfa_session_grants": {
+                  Row: {
+                    "method": string,"session_id": string,"user_id": string,"verified_at": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "method": string,"session_id": string,"user_id": string,"verified_at"?: string
+                  }
+                  Update: {
+                    "method"?: string,"session_id"?: string,"user_id"?: string,"verified_at"?: string
+                  }
+                  Relationships: [
+                    
+                  ]
                 },"modules": {
                   Row: {
                     "default_on": boolean,"depends_on": (string)[],"is_core": boolean,"key": string,"name_bn": string,"name_en": string,"sort": number
@@ -277,6 +695,26 @@
       referencedColumns: ["key"]
     }
                   ]
+                },"onboarding_progress": {
+                  Row: {
+                    "data": NonNullable<Json>,"institution_id": string,"status": string,"step_key": string,"updated_at": string,"updated_by": string | null
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "data"?: NonNullable<Json>,"institution_id": string,"status"?: string,"step_key": string,"updated_at"?: string,"updated_by"?: string | null
+                  }
+                  Update: {
+                    "data"?: NonNullable<Json>,"institution_id"?: string,"status"?: string,"step_key"?: string,"updated_at"?: string,"updated_by"?: string | null
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "onboarding_progress_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
                 },"permissions": {
                   Row: {
                     "group_key": string,"key": string,"label_bn": string,"label_en": string,"owner_only": boolean,"platform_only": boolean
@@ -359,6 +797,46 @@
       referencedColumns: ["id"]
     }
                   ]
+                },"public_form_entries": {
+                  Row: {
+                    "created_at": string,"device_hash": string | null,"fields": NonNullable<Json>,"form_key": string,"id": string,"institution_id": string,"lead_id": string | null,"phone_norm": string | null,"reasons": (string)[],"reviewed_at": string | null,"reviewed_by": string | null,"score": number,"status": string,"verified_phone_at": string | null
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "created_at"?: string,"device_hash"?: string | null,"fields": NonNullable<Json>,"form_key": string,"id"?: string,"institution_id": string,"lead_id"?: string | null,"phone_norm"?: string | null,"reasons"?: (string)[],"reviewed_at"?: string | null,"reviewed_by"?: string | null,"score"?: number,"status": string,"verified_phone_at"?: string | null
+                  }
+                  Update: {
+                    "created_at"?: string,"device_hash"?: string | null,"fields"?: NonNullable<Json>,"form_key"?: string,"id"?: string,"institution_id"?: string,"lead_id"?: string | null,"phone_norm"?: string | null,"reasons"?: (string)[],"reviewed_at"?: string | null,"reviewed_by"?: string | null,"score"?: number,"status"?: string,"verified_phone_at"?: string | null
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "public_form_entries_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
+                },"public_form_hits": {
+                  Row: {
+                    "at": string,"form_key": string,"id": number,"institution_id": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "at"?: string,"form_key": string,"id"?: never,"institution_id": string
+                  }
+                  Update: {
+                    "at"?: string,"form_key"?: string,"id"?: never,"institution_id"?: string
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "public_form_hits_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
                 },"push_devices": {
                   Row: {
                     "app_version": string | null,"channel_on": boolean,"checked_at": string,"device_id": string,"device_label": string | null,"has_token": boolean,"last_institution_id": string | null,"permission": string,"platform": string,"token_error": string | null,"user_id": string,"version_code": number | null
@@ -413,6 +891,32 @@
       referencedColumns: ["id"]
     }
                   ]
+                },"send_suppressions": {
+                  Row: {
+                    "channel": string,"contact_point_id": string,"created_at": string,"id": number,"institution_id": string,"reason": string,"source": string,"source_ref": string | null
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "channel": string,"contact_point_id": string,"created_at"?: string,"id"?: never,"institution_id": string,"reason": string,"source": string,"source_ref"?: string | null
+                  }
+                  Update: {
+                    "channel"?: string,"contact_point_id"?: string,"created_at"?: string,"id"?: never,"institution_id"?: string,"reason"?: string,"source"?: string,"source_ref"?: string | null
+                  }
+                  Relationships: [
+                    {
+      foreignKeyName: "send_suppressions_contact_point_id_fkey"
+      columns: ["contact_point_id"]
+isOneToOne: false
+      referencedRelation: "contact_points"
+      referencedColumns: ["id"]
+    },{
+      foreignKeyName: "send_suppressions_institution_id_fkey"
+      columns: ["institution_id"]
+isOneToOne: false
+      referencedRelation: "institutions"
+      referencedColumns: ["id"]
+    }
+                  ]
                 },"session_context": {
                   Row: {
                     "entered_at": string,"institution_id": string,"session_id": string,"user_id": string
@@ -493,6 +997,20 @@
                   Relationships: [
                     
                   ]
+                },"user_events": {
+                  Row: {
+                    "action": string,"actor_id": string | null,"at": string,"details": NonNullable<Json>,"id": number,"user_id": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "action": string,"actor_id"?: string | null,"at"?: string,"details"?: NonNullable<Json>,"id"?: never,"user_id": string
+                  }
+                  Update: {
+                    "action"?: string,"actor_id"?: string | null,"at"?: string,"details"?: NonNullable<Json>,"id"?: never,"user_id"?: string
+                  }
+                  Relationships: [
+                    
+                  ]
                 },"user_help_state": {
                   Row: {
                     "key": string,"seen_at": string,"user_id": string
@@ -507,6 +1025,20 @@
                   Relationships: [
                     
                   ]
+                },"user_sessions": {
+                  Row: {
+                    "app_version": string | null,"created_at": string,"device_key": string | null,"ip_prefix": string | null,"label": string | null,"last_seen_at": string,"mfa_at": string | null,"platform": string,"revoke_reason": string | null,"revoked_at": string | null,"revoked_by": string | null,"session_id": string,"user_id": string
+                  }
+                  ComputedFields: never
+                  Insert: {
+                    "app_version"?: string | null,"created_at"?: string,"device_key"?: string | null,"ip_prefix"?: string | null,"label"?: string | null,"last_seen_at"?: string,"mfa_at"?: string | null,"platform"?: string,"revoke_reason"?: string | null,"revoked_at"?: string | null,"revoked_by"?: string | null,"session_id": string,"user_id": string
+                  }
+                  Update: {
+                    "app_version"?: string | null,"created_at"?: string,"device_key"?: string | null,"ip_prefix"?: string | null,"label"?: string | null,"last_seen_at"?: string,"mfa_at"?: string | null,"platform"?: string,"revoke_reason"?: string | null,"revoked_at"?: string | null,"revoked_by"?: string | null,"session_id"?: string,"user_id"?: string
+                  }
+                  Relationships: [
+                    
+                  ]
                 },"whats_new": {
                   Row: {
                     "created_at": string,"items_bn": (string)[],"items_en": (string)[],"key": string,"min_version_code": number,"released_on": string,"title_bn": string,"title_en": string
@@ -536,21 +1068,51 @@
 "app_version_policy":
 { Args: Record<PropertyKey, never>; Returns: Json
                            },
+"apply_pack":
+{ Args: { "p_level_key": string,"p_pack_id": string,"p_preview"?: boolean }; Returns: Json
+                           },
+"archive_field":
+{ Args: { "p_archived": boolean,"p_id": string }; Returns: undefined
+                           },
 "bd_mobile":
 { Args: { "p_text": string }; Returns: string
                            },
 "bd_mobiles":
 { Args: { "p_text": string }; Returns: (string)[]
                            },
+"block_add":
+{ Args: { "p_days"?: number,"p_kind": string,"p_reason"?: string,"p_value": string }; Returns: string
+                           },
+"block_import":
+{ Args: { "p_numbers": (string)[] }; Returns: Json
+                           },
+"block_remove":
+{ Args: { "p_kind": string,"p_value": string }; Returns: undefined
+                           },
 "boot_info":
 { Args: Record<PropertyKey, never>; Returns: Json
                            },
+"can_message":
+{ Args: { "p_at"?: string,"p_channel": string,"p_class": string,"p_kind": string,"p_value": string }; Returns: Json
+                           },
 "can_write":
 { Args: Record<PropertyKey, never>; Returns: boolean
                            },
+"cancel_closing":
+{ Args: Record<PropertyKey, never>; Returns: undefined
+                           },
 "change_invitation_role":
 { Args: { "p_id": string,"p_role_key": string }; Returns: undefined
                            },
+"consent_get":
+{ Args: { "p_kind": string,"p_value": string }; Returns: Json
+                           },
+"consent_record":
+{ Args: { "p_action": string,"p_channels": (string)[],"p_kind": string,"p_method": string,"p_note"?: string,"p_value": string }; Returns: Json
+                           },
+"create_institution":
+{ Args: { "p_accept_terms_version": string,"p_name": string,"p_name_bn"?: string,"p_phone": string,"p_slug": string }; Returns: Json
+                           },
 "create_invitation":
 { Args: { "p_expires_in_days"?: number,"p_language"?: string,"p_max_uses"?: number,"p_method": string,"p_name_hint"?: string,"p_role_key": string,"p_scope"?: Json,"p_target": string,"p_team_lead_id"?: string }; Returns: Json
                            },
@@ -560,9 +1122,42 @@
 "current_role_key":
 { Args: Record<PropertyKey, never>; Returns: string
                            },
+"delete_field":
+{ Args: { "p_id": string }; Returns: undefined
+                           },
+"export_cancel":
+{ Args: { "p_job_id": string }; Returns: undefined
+                           },
+"export_claim":
+{ Args: Record<PropertyKey, never>; Returns: Json
+                           },
+"export_mark_downloaded":
+{ Args: { "p_job_id": string }; Returns: undefined
+                           },
+"export_page":
+{ Args: { "p_after"?: string,"p_job_id": string,"p_limit"?: number,"p_table": string }; Returns: Json
+                           },
+"export_report":
+{ Args: { "p_error"?: string,"p_job_id": string,"p_parts": Json,"p_progress": number,"p_row_counts": Json,"p_status": string }; Returns: string
+                           },
+"export_start":
+{ Args: { "p_format"?: string,"p_scope"?: Json }; Returns: string
+                           },
+"export_tables":
+{ Args: Record<PropertyKey, never>; Returns: (string)[]
+                           },
 "forget_my_device":
 { Args: { "p_device_id": string }; Returns: undefined
                            },
+"form_entries":
+{ Args: { "p_before"?: string,"p_tab"?: string }; Returns: Json
+                           },
+"form_entries_review":
+{ Args: { "p_action": string,"p_ids": (string)[] }; Returns: Json
+                           },
+"get_form":
+{ Args: { "p_form_key": string,"p_level_id"?: string }; Returns: Json
+                           },
 "get_modules":
 { Args: Record<PropertyKey, never>; Returns: Json
                            },
@@ -578,6 +1173,12 @@
 "has_platform_permission":
 { Args: { "p_perm": string }; Returns: boolean
                            },
+"inbound_link":
+{ Args: { "p_channel": string,"p_rotate"?: boolean }; Returns: Json
+                           },
+"inbound_receive":
+{ Args: { "p_body": string,"p_channel": string,"p_from": string,"p_provider_msg_id": string,"p_token": string }; Returns: Json
+                           },
 "institution_readable":
 { Args: Record<PropertyKey, never>; Returns: boolean
                            },
@@ -599,6 +1200,9 @@
 "is_platform_admin":
 { Args: Record<PropertyKey, never>; Returns: boolean
                            },
+"make_recovery_codes":
+{ Args: Record<PropertyKey, never>; Returns: (string)[]
+                           },
 "mark_invitation_sent":
 { Args: { "p_id": string }; Returns: Json
                            },
@@ -646,9 +1250,55 @@
         isOneToOne: false
         isSetofReturn: true
       } },
+"my_security_status":
+{ Args: Record<PropertyKey, never>; Returns: Json
+                           },
+"my_sessions":
+{ Args: Record<PropertyKey, never>; Returns: {
+              "app_version": string | null,
+"created_at": string,
+"device_key": string | null,
+"ip_prefix": string | null,
+"label": string | null,
+"last_seen_at": string,
+"mfa_at": string | null,
+"platform": string,
+"revoke_reason": string | null,
+"revoked_at": string | null,
+"revoked_by": string | null,
+"session_id": string,
+"user_id": string
+            }[]
+                          SetofOptions: {
+        from: "*"
+        to: "user_sessions"
+        isOneToOne: false
+        isSetofReturn: true
+      } },
 "my_unread_counts":
 { Args: Record<PropertyKey, never>; Returns: Json
                            },
+"onboarding_checklist":
+{ Args: Record<PropertyKey, never>; Returns: Json
+                           },
+"onboarding_finish":
+{ Args: Record<PropertyKey, never>; Returns: undefined
+                           },
+"onboarding_get":
+{ Args: Record<PropertyKey, never>; Returns: Json
+                           },
+"onboarding_save_step":
+{ Args: { "p_data": Json,"p_skip"?: boolean,"p_step": string }; Returns: Json
+                           },
+"optout_page":
+{ Args: { "p_token": string }; Returns: Json
+                           },
+"optout_page_submit":
+{ Args: { "p_all": boolean,"p_ip_hash"?: string,"p_token": string,"p_user_agent"?: string }; Returns: boolean
+                           },
+"optouts_list":
+{ Args: { "p_before"?: string,"p_channel"?: string,"p_limit"?: number }; Returns: Json
+                           },
 "platform_create_institution":
 { Args: { "p_name": string,"p_name_bn"?: string,"p_owner_email": string,"p_owner_name"?: string,"p_slug": string }; Returns: Json
                            },
@@ -660,6 +1310,9 @@
               "account_owner_email": string,"active_members": number,"created_at": string,"id": string,"name": string,"pending_invites": number,"slug": string,"status": string
             }[]
                            },
+"platform_restore_institution":
+{ Args: { "p_id": string,"p_reason": string }; Returns: undefined
+                           },
 "platform_set_config":
 { Args: { "p_key": string,"p_value": Json }; Returns: undefined
                            },
@@ -669,6 +1322,21 @@
 "platform_whoami":
 { Args: Record<PropertyKey, never>; Returns: Json
                            },
+"public_form_info":
+{ Args: { "p_form_key": string,"p_slug": string }; Returns: Json
+                           },
+"public_submit":
+{ Args: { "p_device_hash"?: string,"p_fields": Json,"p_form_token": string,"p_honeypot"?: string }; Returns: Json
+                           },
+"public_verify_code":
+{ Args: { "p_code": string,"p_verification_id": string }; Returns: Json
+                           },
+"publish_consent_text":
+{ Args: { "p_channels": (string)[],"p_form_key": string,"p_text_bn": string,"p_text_en": string }; Returns: number
+                           },
+"publish_form":
+{ Args: { "p_expected_version": number,"p_form_key": string,"p_layout": Json,"p_level_id": string }; Returns: number
+                           },
 "push_ack":
 { Args: { "p_id": string }; Returns: undefined
                            },
@@ -681,12 +1349,30 @@
 "push_report":
 { Args: { "p_results": Json }; Returns: number
                            },
+"report_app_session":
+{ Args: { "p_app_version"?: string,"p_device_key": string,"p_label": string,"p_platform"?: string }; Returns: Json
+                           },
+"report_not_me":
+{ Args: Record<PropertyKey, never>; Returns: undefined
+                           },
+"request_closing":
+{ Args: { "p_name_confirm": string,"p_now"?: boolean }; Returns: Json
+                           },
+"reset_member_two_step":
+{ Args: { "p_sign_out"?: boolean,"p_user_id": string }; Returns: undefined
+                           },
 "reset_terms":
 { Args: { "p_keys"?: (string)[] }; Returns: number
                            },
 "revoke_invitation":
 { Args: { "p_id": string }; Returns: undefined
                            },
+"revoke_my_sessions":
+{ Args: { "p_session_id"?: string }; Returns: number
+                           },
+"save_field":
+{ Args: { "p_config"?: Json,"p_entity": string,"p_flags"?: Json,"p_id"?: string,"p_key": string,"p_label_bn": string,"p_label_en": string,"p_type": string }; Returns: string
+                           },
 "send_test_push":
 { Args: Record<PropertyKey, never>; Returns: Json
                            },
@@ -705,9 +1391,21 @@
 "set_terms":
 { Args: { "p_items": Json }; Returns: number
                            },
+"sign_out_member":
+{ Args: { "p_user_id": string }; Returns: number
+                           },
+"slug_available":
+{ Args: { "p_slug": string }; Returns: boolean
+                           },
+"staff_security":
+{ Args: Record<PropertyKey, never>; Returns: Json
+                           },
 "switch_institution":
 { Args: { "p_institution_id": string }; Returns: Json
                            },
+"use_recovery_code":
+{ Args: { "p_code": string }; Returns: Json
+                           },
 "whats_new_for":
 { Args: { "p_version_code": number }; Returns: Json
                            }
