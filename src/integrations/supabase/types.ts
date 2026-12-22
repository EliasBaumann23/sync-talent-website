export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "17.1"
  }
  public: {
    Tables: {
      careers_admin_users: {
        Row: {
          active: boolean
          created_at: string
          role: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          created_at?: string
          role: string
          updated_at?: string
          user_id: string
        }
        Update: {
          active?: boolean
          created_at?: string
          role?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      careers_application_documents: {
        Row: {
          application_id: string
          backed_up_at: string | null
          backup_removed_at: string | null
          backup_verified_at: string | null
          bucket: string
          created_at: string
          deleted_at: string | null
          detected_type: string
          id: string
          inspected_at: string | null
          inspection_engine: string | null
          inspection_sha256: string | null
          inspection_status: string
          kind: string
          original_filename: string
          released_at: string | null
          scan_attempts: number
          scan_engine: string | null
          scan_last_error_code: string | null
          scan_locked_until: string | null
          scan_next_attempt_at: string
          scan_sha256: string | null
          scan_status: string
          scanned_at: string | null
          sha256: string
          size_bytes: number
          storage_path: string
        }
        ComputedFields: never
        Insert: {
          application_id: string
          backed_up_at?: string | null
          backup_removed_at?: string | null
          backup_verified_at?: string | null
          bucket?: string
          created_at?: string
          deleted_at?: string | null
          detected_type: string
          id?: string
          inspected_at?: string | null
          inspection_engine?: string | null
          inspection_sha256?: string | null
          inspection_status?: string
          kind?: string
          original_filename: string
          released_at?: string | null
          scan_attempts?: number
          scan_engine?: string | null
          scan_last_error_code?: string | null
          scan_locked_until?: string | null
          scan_next_attempt_at?: string
          scan_sha256?: string | null
          scan_status?: string
          scanned_at?: string | null
          sha256: string
          size_bytes: number
          storage_path: string
        }
        Update: {
          application_id?: string
          backed_up_at?: string | null
          backup_removed_at?: string | null
          backup_verified_at?: string | null
          bucket?: string
          created_at?: string
          deleted_at?: string | null
          detected_type?: string
          id?: string
          inspected_at?: string | null
          inspection_engine?: string | null
          inspection_sha256?: string | null
          inspection_status?: string
          kind?: string
          original_filename?: string
          released_at?: string | null
          scan_attempts?: number
          scan_engine?: string | null
          scan_last_error_code?: string | null
          scan_locked_until?: string | null
          scan_next_attempt_at?: string
          scan_sha256?: string | null
          scan_status?: string
          scanned_at?: string | null
          sha256?: string
          size_bytes?: number
          storage_path?: string
        }
        Relationships: [
          {
            foreignKeyName: "careers_application_documents_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: false
            referencedRelation: "careers_applications"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_application_events: {
        Row: {
          actor_user_id: string | null
          application_id: string | null
          candidate_id: string | null
          created_at: string
          detail: NonNullable<Json>
          event_type: string
          id: string
        }
        ComputedFields: never
        Insert: {
          actor_user_id?: string | null
          application_id?: string | null
          candidate_id?: string | null
          created_at?: string
          detail?: NonNullable<Json>
          event_type: string
          id?: string
        }
        Update: {
          actor_user_id?: string | null
          application_id?: string | null
          candidate_id?: string | null
          created_at?: string
          detail?: NonNullable<Json>
          event_type?: string
          id?: string
        }
        Relationships: [
          {
            foreignKeyName: "careers_application_events_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: false
            referencedRelation: "careers_applications"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "careers_application_events_candidate_id_fkey"
            columns: ["candidate_id"]
            isOneToOne: false
            referencedRelation: "careers_candidates"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_application_notes: {
        Row: {
          application_id: string
          author_user_id: string
          body: string
          created_at: string
          id: string
        }
        ComputedFields: never
        Insert: {
          application_id: string
          author_user_id: string
          body: string
          created_at?: string
          id?: string
        }
        Update: {
          application_id?: string
          author_user_id?: string
          body?: string
          created_at?: string
          id?: string
        }
        Relationships: [
          {
            foreignKeyName: "careers_application_notes_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: false
            referencedRelation: "careers_applications"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_applications: {
        Row: {
          anonymized_at: string | null
          candidate_id: string | null
          comments: string | null
          id: string
          idempotency_key: string | null
          job_id: string
          language: string
          match_status: string
          matched_candidate_id: string | null
          reference: string
          repeat_of: string | null
          retention_until: string | null
          source: string
          status: string
          status_changed_at: string
          submitted_at: string
          submitted_email: string | null
          submitted_email_normalized: string | null
          submitted_first_name: string | null
          submitted_last_name: string | null
          submitted_linkedin_url: string | null
          submitted_location: string | null
          submitted_phone: string | null
          submitted_position: string | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          anonymized_at?: string | null
          candidate_id?: string | null
          comments?: string | null
          id?: string
          idempotency_key?: string | null
          job_id: string
          language?: string
          match_status?: string
          matched_candidate_id?: string | null
          reference: string
          repeat_of?: string | null
          retention_until?: string | null
          source?: string
          status?: string
          status_changed_at?: string
          submitted_at?: string
          submitted_email?: string | null
          submitted_email_normalized?: string | null
          submitted_first_name?: string | null
          submitted_last_name?: string | null
          submitted_linkedin_url?: string | null
          submitted_location?: string | null
          submitted_phone?: string | null
          submitted_position?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          anonymized_at?: string | null
          candidate_id?: string | null
          comments?: string | null
          id?: string
          idempotency_key?: string | null
          job_id?: string
          language?: string
          match_status?: string
          matched_candidate_id?: string | null
          reference?: string
          repeat_of?: string | null
          retention_until?: string | null
          source?: string
          status?: string
          status_changed_at?: string
          submitted_at?: string
          submitted_email?: string | null
          submitted_email_normalized?: string | null
          submitted_first_name?: string | null
          submitted_last_name?: string | null
          submitted_linkedin_url?: string | null
          submitted_location?: string | null
          submitted_phone?: string | null
          submitted_position?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "careers_applications_candidate_id_fkey"
            columns: ["candidate_id"]
            isOneToOne: false
            referencedRelation: "careers_candidates"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "careers_applications_job_id_fkey"
            columns: ["job_id"]
            isOneToOne: false
            referencedRelation: "careers_jobs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "careers_applications_matched_candidate_id_fkey"
            columns: ["matched_candidate_id"]
            isOneToOne: false
            referencedRelation: "careers_candidates"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "careers_applications_repeat_of_fkey"
            columns: ["repeat_of"]
            isOneToOne: false
            referencedRelation: "careers_applications"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_apply_limits: {
        Row: {
          bucket: string
          expires_at: string
          hits: number
          window_start: string
        }
        ComputedFields: never
        Insert: {
          bucket: string
          expires_at: string
          hits?: number
          window_start: string
        }
        Update: {
          bucket?: string
          expires_at?: string
          hits?: number
          window_start?: string
        }
        Relationships: []
      }
      careers_candidates: {
        Row: {
          anonymized_at: string | null
          created_at: string
          current_location: string | null
          current_position: string | null
          email: string | null
          email_normalized: string | null
          first_name: string | null
          id: string
          identity_verified: boolean
          last_name: string | null
          linkedin_url: string | null
          merged_into: string | null
          phone: string | null
          phone_normalized: string | null
          preferred_language: string
          retention_class: string
          retention_exception_note: string | null
          retention_until: string | null
          source: string
          source_reference: string | null
          talent_pool: boolean
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          anonymized_at?: string | null
          created_at?: string
          current_location?: string | null
          current_position?: string | null
          email?: string | null
          email_normalized?: string | null
          first_name?: string | null
          id?: string
          identity_verified?: boolean
          last_name?: string | null
          linkedin_url?: string | null
          merged_into?: string | null
          phone?: string | null
          phone_normalized?: string | null
          preferred_language?: string
          retention_class?: string
          retention_exception_note?: string | null
          retention_until?: string | null
          source?: string
          source_reference?: string | null
          talent_pool?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          anonymized_at?: string | null
          created_at?: string
          current_location?: string | null
          current_position?: string | null
          email?: string | null
          email_normalized?: string | null
          first_name?: string | null
          id?: string
          identity_verified?: boolean
          last_name?: string | null
          linkedin_url?: string | null
          merged_into?: string | null
          phone?: string | null
          phone_normalized?: string | null
          preferred_language?: string
          retention_class?: string
          retention_exception_note?: string | null
          retention_until?: string | null
          source?: string
          source_reference?: string | null
          talent_pool?: boolean
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "careers_candidates_merged_into_fkey"
            columns: ["merged_into"]
            isOneToOne: false
            referencedRelation: "careers_candidates"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_clients: {
        Row: {
          country: string | null
          created_at: string
          id: string
          industry: string | null
          internal_notes: string | null
          name: string
          updated_at: string
          website: string | null
        }
        ComputedFields: never
        Insert: {
          country?: string | null
          created_at?: string
          id?: string
          industry?: string | null
          internal_notes?: string | null
          name: string
          updated_at?: string
          website?: string | null
        }
        Update: {
          country?: string | null
          created_at?: string
          id?: string
          industry?: string | null
          internal_notes?: string | null
          name?: string
          updated_at?: string
          website?: string | null
        }
        Relationships: []
      }
      careers_consents: {
        Row: {
          action: string
          application_id: string | null
          candidate_id: string | null
          id: string
          language: string
          notice_id: string
          provenance: string
          purpose: string
          recorded_at: string
          recorded_by: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          application_id?: string | null
          candidate_id?: string | null
          id?: string
          language: string
          notice_id: string
          provenance?: string
          purpose: string
          recorded_at?: string
          recorded_by?: string | null
        }
        Update: {
          action?: string
          application_id?: string | null
          candidate_id?: string | null
          id?: string
          language?: string
          notice_id?: string
          provenance?: string
          purpose?: string
          recorded_at?: string
          recorded_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "careers_consents_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: false
            referencedRelation: "careers_applications"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "careers_consents_candidate_id_fkey"
            columns: ["candidate_id"]
            isOneToOne: false
            referencedRelation: "careers_candidates"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "careers_consents_notice_id_fkey"
            columns: ["notice_id"]
            isOneToOne: false
            referencedRelation: "careers_privacy_notices"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_data_requests: {
        Row: {
          application_id: string | null
          candidate_id: string | null
          completed_at: string | null
          created_at: string
          created_by: string | null
          due_at: string | null
          handled_by: string | null
          id: string
          outcome_note: string | null
          received_at: string
          request_type: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          application_id?: string | null
          candidate_id?: string | null
          completed_at?: string | null
          created_at?: string
          created_by?: string | null
          due_at?: string | null
          handled_by?: string | null
          id?: string
          outcome_note?: string | null
          received_at?: string
          request_type: string
          status?: string
          updated_at?: string
        }
        Update: {
          application_id?: string | null
          candidate_id?: string | null
          completed_at?: string | null
          created_at?: string
          created_by?: string | null
          due_at?: string | null
          handled_by?: string | null
          id?: string
          outcome_note?: string | null
          received_at?: string
          request_type?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "careers_data_requests_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: false
            referencedRelation: "careers_applications"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "careers_data_requests_candidate_id_fkey"
            columns: ["candidate_id"]
            isOneToOne: false
            referencedRelation: "careers_candidates"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_download_grants: {
        Row: {
          actor_user_id: string
          application_id: string
          authorized_at: string
          document_id: string
          expires_at: string
          id: string
          token_sha256: string
          used_at: string | null
        }
        ComputedFields: never
        Insert: {
          actor_user_id: string
          application_id: string
          authorized_at?: string
          document_id: string
          expires_at: string
          id?: string
          token_sha256: string
          used_at?: string | null
        }
        Update: {
          actor_user_id?: string
          application_id?: string
          authorized_at?: string
          document_id?: string
          expires_at?: string
          id?: string
          token_sha256?: string
          used_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "careers_download_grants_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: false
            referencedRelation: "careers_applications"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "careers_download_grants_document_id_fkey"
            columns: ["document_id"]
            isOneToOne: false
            referencedRelation: "careers_application_documents"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_email_outbox: {
        Row: {
          application_id: string
          attempts: number
          created_at: string
          delivered_at: string | null
          id: string
          kind: string
          language: string
          last_error_code: string | null
          locked_until: string | null
          next_attempt_at: string
          provider_message_id: string | null
          sent_at: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          application_id: string
          attempts?: number
          created_at?: string
          delivered_at?: string | null
          id?: string
          kind: string
          language?: string
          last_error_code?: string | null
          locked_until?: string | null
          next_attempt_at?: string
          provider_message_id?: string | null
          sent_at?: string | null
          status?: string
          updated_at?: string
        }
        Update: {
          application_id?: string
          attempts?: number
          created_at?: string
          delivered_at?: string | null
          id?: string
          kind?: string
          language?: string
          last_error_code?: string | null
          locked_until?: string | null
          next_attempt_at?: string
          provider_message_id?: string | null
          sent_at?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "careers_email_outbox_application_id_fkey"
            columns: ["application_id"]
            isOneToOne: false
            referencedRelation: "careers_applications"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_erasure_log: {
        Row: {
          application_id: string | null
          candidate_id: string | null
          erased_at: string
          erased_by: string | null
          id: string
          reason: string
          scope: string
        }
        ComputedFields: never
        Insert: {
          application_id?: string | null
          candidate_id?: string | null
          erased_at?: string
          erased_by?: string | null
          id?: string
          reason: string
          scope: string
        }
        Update: {
          application_id?: string | null
          candidate_id?: string | null
          erased_at?: string
          erased_by?: string | null
          id?: string
          reason?: string
          scope?: string
        }
        Relationships: []
      }
      careers_job_events: {
        Row: {
          actor_user_id: string | null
          created_at: string
          event_type: string
          id: string
          job_id: string
          new_status: string | null
          previous_status: string | null
        }
        ComputedFields: never
        Insert: {
          actor_user_id?: string | null
          created_at?: string
          event_type: string
          id?: string
          job_id: string
          new_status?: string | null
          previous_status?: string | null
        }
        Update: {
          actor_user_id?: string | null
          created_at?: string
          event_type?: string
          id?: string
          job_id?: string
          new_status?: string | null
          previous_status?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "careers_job_events_job_id_fkey"
            columns: ["job_id"]
            isOneToOne: false
            referencedRelation: "careers_jobs"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_job_runs: {
        Row: {
          error_code: string | null
          failed: number
          finished_at: string | null
          id: string
          job: string
          lock_expires_at: string
          processed: number
          started_at: string
          status: string
        }
        ComputedFields: never
        Insert: {
          error_code?: string | null
          failed?: number
          finished_at?: string | null
          id?: string
          job: string
          lock_expires_at: string
          processed?: number
          started_at?: string
          status?: string
        }
        Update: {
          error_code?: string | null
          failed?: number
          finished_at?: string | null
          id?: string
          job?: string
          lock_expires_at?: string
          processed?: number
          started_at?: string
          status?: string
        }
        Relationships: []
      }
      careers_jobs: {
        Row: {
          about_opportunity: string
          application_instructions: string | null
          application_method: string
          application_url: string | null
          candidate_profile: string
          city: string | null
          client_id: string | null
          client_publication_approved: boolean
          client_visibility: string
          country: string
          created_at: string
          created_by: string | null
          employment_type: string
          expires_at: string | null
          function: string
          id: string
          industry: string | null
          location_display: string
          mandate: string
          opportunity_offers: string
          public_company_description: string
          public_company_logo_url: string | null
          public_company_name: string | null
          public_company_website: string | null
          published_at: string | null
          reference: string
          remote_eligibility: string | null
          responsibilities: string
          salary_currency: string | null
          salary_max: number | null
          salary_min: number | null
          salary_notes: string | null
          salary_period: string | null
          salary_visibility: boolean
          seniority: string | null
          slug: string
          state_region: string | null
          status: string
          summary: string
          title: string
          updated_at: string
          updated_by: string | null
          work_model: string
          careers_public_payload: Json | null
        }
        ComputedFields: "careers_public_payload"
        Insert: {
          about_opportunity?: string
          application_instructions?: string | null
          application_method?: string
          application_url?: string | null
          candidate_profile?: string
          city?: string | null
          client_id?: string | null
          client_publication_approved?: boolean
          client_visibility?: string
          country?: string
          created_at?: string
          created_by?: string | null
          employment_type?: string
          expires_at?: string | null
          function?: string
          id?: string
          industry?: string | null
          location_display?: string
          mandate?: string
          opportunity_offers?: string
          public_company_description?: string
          public_company_logo_url?: string | null
          public_company_name?: string | null
          public_company_website?: string | null
          published_at?: string | null
          reference: string
          remote_eligibility?: string | null
          responsibilities?: string
          salary_currency?: string | null
          salary_max?: number | null
          salary_min?: number | null
          salary_notes?: string | null
          salary_period?: string | null
          salary_visibility?: boolean
          seniority?: string | null
          slug: string
          state_region?: string | null
          status?: string
          summary?: string
          title: string
          updated_at?: string
          updated_by?: string | null
          work_model?: string
        }
        Update: {
          about_opportunity?: string
          application_instructions?: string | null
          application_method?: string
          application_url?: string | null
          candidate_profile?: string
          city?: string | null
          client_id?: string | null
          client_publication_approved?: boolean
          client_visibility?: string
          country?: string
          created_at?: string
          created_by?: string | null
          employment_type?: string
          expires_at?: string | null
          function?: string
          id?: string
          industry?: string | null
          location_display?: string
          mandate?: string
          opportunity_offers?: string
          public_company_description?: string
          public_company_logo_url?: string | null
          public_company_name?: string | null
          public_company_website?: string | null
          published_at?: string | null
          reference?: string
          remote_eligibility?: string | null
          responsibilities?: string
          salary_currency?: string | null
          salary_max?: number | null
          salary_min?: number | null
          salary_notes?: string | null
          salary_period?: string | null
          salary_visibility?: boolean
          seniority?: string | null
          slug?: string
          state_region?: string | null
          status?: string
          summary?: string
          title?: string
          updated_at?: string
          updated_by?: string | null
          work_model?: string
        }
        Relationships: [
          {
            foreignKeyName: "careers_jobs_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "careers_clients"
            referencedColumns: ["id"]
          },
        ]
      }
      careers_privacy_notices: {
        Row: {
          content_sha256: string
          created_at: string
          created_by: string | null
          effective_from: string
          id: string
          language: string
          public_url: string
          version: string
        }
        ComputedFields: never
        Insert: {
          content_sha256: string
          created_at?: string
          created_by?: string | null
          effective_from: string
          id?: string
          language: string
          public_url: string
          version: string
        }
        Update: {
          content_sha256?: string
          created_at?: string
          created_by?: string | null
          effective_from?: string
          id?: string
          language?: string
          public_url?: string
          version?: string
        }
        Relationships: []
      }
      careers_public_positions: {
        Row: {
          expires_at: string | null
          payload: NonNullable<Json>
          published_at: string
          slug: string
        }
        ComputedFields: never
        Insert: {
          expires_at?: string | null
          payload: NonNullable<Json>
          published_at: string
          slug: string
        }
        Update: {
          expires_at?: string | null
          payload?: NonNullable<Json>
          published_at?: string
          slug?: string
        }
        Relationships: []
      }
      careers_retention_settings: {
        Row: {
          id: boolean
          recruitment_months: number
          talent_pool_months: number
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          id?: boolean
          recruitment_months?: number
          talent_pool_months?: number
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          id?: boolean
          recruitment_months?: number
          talent_pool_months?: number
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: []
      }
      careers_upload_intents: {
        Row: {
          consumed_at: string | null
          created_at: string
          expires_at: string
          id: string
          idempotency_key: string
          job_id: string
          payload_sha256: string | null
          removed_at: string | null
          storage_path: string
          token_sha256: string | null
        }
        ComputedFields: never
        Insert: {
          consumed_at?: string | null
          created_at?: string
          expires_at: string
          id?: string
          idempotency_key: string
          job_id: string
          payload_sha256?: string | null
          removed_at?: string | null
          storage_path: string
          token_sha256?: string | null
        }
        Update: {
          consumed_at?: string | null
          created_at?: string
          expires_at?: string
          id?: string
          idempotency_key?: string
          job_id?: string
          payload_sha256?: string | null
          removed_at?: string | null
          storage_path?: string
          token_sha256?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "careers_upload_intents_job_id_fkey"
            columns: ["job_id"]
            isOneToOne: false
            referencedRelation: "careers_jobs"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      careers_actor: { Args: Record<PropertyKey, never>; Returns: string }
      careers_apply_limit_hit: {
        Args: { p_bucket: string; p_max: number; p_window: string }
        Returns: boolean
      }
      careers_apply_limits_purge: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      careers_export_snapshot: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      careers_job_finish: {
        Args: {
          p_error_code: string
          p_failed: number
          p_processed: number
          p_run: string
          p_succeeded: boolean
        }
        Returns: boolean
      }
      careers_job_start: {
        Args: { p_job: string; p_max_runtime: string }
        Returns: string
      }
      careers_native_applications_enabled: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      careers_public_jobs: {
        Args: { job_slug?: string; page_offset?: number; page_size?: number }
        Returns: Json
      }
      careers_public_payload: {
        Args: {
          j: Omit<
            Database["public"]["Tables"]["careers_jobs"]["Row"],
            Database["public"]["Tables"]["careers_jobs"]["ComputedFields"]
          >
        }
        Returns: Json
      }
      careers_record_document_checks: {
        Args: {
          p_document: string
          p_inspection: string
          p_inspection_engine: string
          p_scan: string
          p_scan_engine: string
          p_sha256: string
        }
        Returns: Json
      }
      careers_role: { Args: Record<PropertyKey, never>; Returns: string }
      careers_submit_application: {
        Args: {
          p_attempt: string
          p_file: Json
          p_payload: Json
          p_token_sha256: string
        }
        Returns: Json
      }
      careers_upload_intent_open: {
        Args: {
          p_max_open_job: number
          p_max_open_total: number
          p_slug: string
          p_token_sha256: string
          p_ttl: string
        }
        Returns: Json
      }
      careers_use_download_grant: { Args: { p_token: string }; Returns: Json }
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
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
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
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
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {},
  },
} as const
