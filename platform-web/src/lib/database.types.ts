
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
                },"institutions": {
                  Row: {
                    "account_owner_id": string | null,"created_at": string,"id": string,"is_practice": boolean,"name": string,"name_bn": string | null,"slug": string,"status": string,"time_zone": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "account_owner_id"?: string | null,"created_at"?: string,"id"?: string,"is_practice"?: boolean,"name": string,"name_bn"?: string | null,"slug": string,"status"?: string,"time_zone"?: string,"updated_at"?: string
                  }
                  Update: {
                    "account_owner_id"?: string | null,"created_at"?: string,"id"?: string,"is_practice"?: boolean,"name"?: string,"name_bn"?: string | null,"slug"?: string,"status"?: string,"time_zone"?: string,"updated_at"?: string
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
                },"profiles": {
                  Row: {
                    "avatar_url": string | null,"created_at": string,"email": string | null,"full_name": string | null,"id": string,"last_institution_id": string | null,"list_design": string,"must_change_password": boolean,"phone": string | null,"updated_at": string,"whatsapp_number": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "avatar_url"?: string | null,"created_at"?: string,"email"?: string | null,"full_name"?: string | null,"id": string,"last_institution_id"?: string | null,"list_design"?: string,"must_change_password"?: boolean,"phone"?: string | null,"updated_at"?: string,"whatsapp_number"?: string | null
                  }
                  Update: {
                    "avatar_url"?: string | null,"created_at"?: string,"email"?: string | null,"full_name"?: string | null,"id"?: string,"last_institution_id"?: string | null,"list_design"?: string,"must_change_password"?: boolean,"phone"?: string | null,"updated_at"?: string,"whatsapp_number"?: string | null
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
                }
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "accept_invitation":
{ Args: { "p_code"?: string,"p_token"?: string }; Returns: Json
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
"get_settings":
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
"mfa_satisfied":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"my_institutions":
{ Args: Record<PropertyKey, never>; Returns: {
              "institution_id": string,"is_current": boolean,"name": string,"name_bn": string,"role_key": string,"slug": string,"status": string
            }[]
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
"platform_set_suspended":
{ Args: { "p_id": string,"p_reason": string,"p_suspended": boolean }; Returns: string
                           },
"platform_whoami":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"revoke_invitation":
{ Args: { "p_id": string }; Returns: undefined
                           },
"set_setting":
{ Args: { "p_expected_version": number,"p_key": string,"p_value": Json }; Returns: Json
                           },
"switch_institution":
{ Args: { "p_institution_id": string }; Returns: Json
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
