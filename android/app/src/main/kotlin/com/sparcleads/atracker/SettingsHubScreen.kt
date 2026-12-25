package com.sparcleads.atracker

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.HubTile
import com.sparcleads.atracker.core.model.SettingsHub
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Tone

private fun section(key: String): Int = when (key) {
    "institution" -> S.string.hub_s_institution
    "admissions" -> S.string.hub_s_admissions
    "leads" -> S.string.hub_s_leads
    "office" -> S.string.hub_s_office
    "data" -> S.string.hub_s_data
    "rules" -> S.string.hub_s_rules
    "communication" -> S.string.hub_s_communication
    else -> S.string.hub_s_team
}

/** Title and one-line description of a tile. */
internal fun tileText(key: String): Pair<Int, Int> = when (key) {
    "fields" -> S.string.hub_fields_t to S.string.hub_fields_d
    "blocklist" -> S.string.hub_blocklist_t to S.string.hub_blocklist_d
    "forms" -> S.string.hub_forms_t to S.string.hub_forms_d
    "instprofile" -> S.string.hub_instprofile_t to S.string.hub_instprofile_d
    "branches" -> S.string.hub_branches_t to S.string.hub_branches_d
    "structure" -> S.string.hub_structure_t to S.string.hub_structure_d
    "branding" -> S.string.hub_branding_t to S.string.hub_branding_d
    "terms" -> S.string.hub_terms_t to S.string.hub_terms_d
    "modules" -> S.string.hub_modules_t to S.string.hub_modules_d
    "securitypolicy" -> S.string.hub_secpolicy_t to S.string.hub_secpolicy_d
    "helpsettings" -> S.string.hub_helpsettings_t to S.string.hub_helpsettings_d
    "dataclosing" -> S.string.hub_dataclosing_t to S.string.hub_dataclosing_d
    "members" -> S.string.hub_members_t to S.string.hub_members_d
    "language" -> S.string.hub_language_t to S.string.hub_language_d
    "types" -> S.string.hub_ityp_t to S.string.hub_ityp_d
    "list:courses" -> S.string.hub_courses_t to S.string.hub_courses_d
    "years" -> S.string.hub_years_t to S.string.hub_years_d
    "admission" -> S.string.hub_admission_t to S.string.hub_admission_d
    "papers" -> S.string.hub_papers_t to S.string.hub_papers_d
    "fees" -> S.string.hub_fees_t to S.string.hub_fees_d
    "workflow" -> S.string.hub_workflow_t to S.string.hub_workflow_d
    "activity" -> S.string.hub_activity_t to S.string.hub_activity_d
    "reportsettings" -> S.string.hub_reportsettings_t to S.string.hub_reportsettings_d
    "creditsettings" -> S.string.hub_creditsettings_t to S.string.hub_creditsettings_d
    "activitysettings" -> S.string.hub_activitysettings_t to S.string.hub_activitysettings_d
    "approvalflows" -> S.string.hub_approvals_t to S.string.hub_approvals_d
    "numbers" -> S.string.hub_numbers_t to S.string.hub_numbers_d
    "documents" -> S.string.hub_documents_t to S.string.hub_documents_d
    "concessions" -> S.string.hub_concessions_t to S.string.hub_concessions_d
    "collection" -> S.string.hub_collection_t to S.string.hub_collection_d
    "selection" -> S.string.hub_selection_t to S.string.hub_selection_d
    "list:pipeline_stages" -> S.string.hub_stages_t to S.string.hub_stages_d
    "list:lead_sources" -> S.string.hub_sources_t to S.string.hub_sources_d
    "boardsettings" -> S.string.hub_board_t to S.string.hub_board_d
    "visitsettings" -> S.string.hub_visits_t to S.string.hub_visits_d
    "voicenotes" -> S.string.vcs_title to S.string.vcs_sub
    "leadcards" -> S.string.hub_cards_t to S.string.hub_cards_d
    "leadfilters" -> S.string.hub_filters_t to S.string.hub_filters_d
    "notnow" -> S.string.hub_notnow_t to S.string.hub_notnow_d
    "feedbacksettings" -> S.string.hub_feedback_t to S.string.hub_feedback_d
    "list:tags" -> S.string.hub_tags_t to S.string.hub_tags_d
    "list:lead_types" -> S.string.hub_types_t to S.string.hub_types_d
    "templates" -> S.string.hub_templates_t to S.string.hub_templates_d
    "selfservice" -> S.string.ssc_title to S.string.ssc_sub
    "onlinepay" -> S.string.opay_title to S.string.opay_sub
    "smssettings" -> S.string.hub_smssettings_t to S.string.hub_smssettings_d
    "emailsettings" -> S.string.hub_emailsettings_t to S.string.hub_emailsettings_d
    "messaging" -> S.string.hub_messaging_t to S.string.hub_messaging_d
    "teams" -> S.string.hub_teams_t to S.string.hub_teams_d
    "referralsettings" -> S.string.hub_referrals_t to S.string.hub_referrals_d
    "aisettings" -> S.string.hub_aisettings_t to S.string.hub_aisettings_d
    "supsettings" -> S.string.hub_supsettings_t to S.string.hub_supsettings_d
    "calendar" -> S.string.hub_calendar_t to S.string.hub_calendar_d
    "import" -> S.string.hub_import_t to S.string.hub_import_d
    "export" -> S.string.hub_export_t to S.string.hub_export_d
    "confighistory" -> S.string.hub_confighistory_t to S.string.hub_confighistory_d
    "integrations" -> S.string.hub_integrations_t to S.string.hub_integrations_d
    "facebook" -> S.string.fb_title to S.string.fb_sub
    "sheets" -> S.string.gs_title to S.string.gs_sub
    "drive" -> S.string.drv_title to S.string.drv_sub
    "assignment" -> S.string.hub_assignment_t to S.string.hub_assignment_d
    "automation" -> S.string.hub_automation_t to S.string.hub_automation_d
    "scoring" -> S.string.hub_scoring_t to S.string.hub_scoring_d
    "sla" -> S.string.hub_sla_t to S.string.hub_sla_d
    "roles" -> S.string.hub_roles_t to S.string.hub_roles_d
    "webaccess" -> S.string.hub_webaccess_t to S.string.hub_webaccess_d
    "doublecall" -> S.string.hub_doublecall_t to S.string.hub_doublecall_d
    "calllock" -> S.string.hub_calllock_t to S.string.hub_calllock_d
    "notifsettings" -> S.string.hub_notifsettings_t to S.string.hub_notifsettings_d
    "studentstab" -> S.string.hub_studentstab_t to S.string.hub_studentstab_d
    "contactsaccess" -> S.string.hub_contactsaccess_t to S.string.hub_contactsaccess_d
    "staffsms" -> S.string.hub_staffsms_t to S.string.hub_staffsms_d
    else -> S.string.hub_callsync_t to S.string.hub_callsync_d
}

/** The letter-badge colour of a section (mockup #85). */
@Composable
private fun sectionTone(key: String): Tone = when (key) {
    "institution", "admissions", "office" -> At.colors.ok
    "leads" -> At.colors.info
    "team" -> At.colors.ai
    "rules" -> At.colors.warn
    "communication" -> At.colors.info
    else -> At.colors.neutral
}

/** Settings (§2.28, mockup #85): the tiles this person may open, by section, with a search box. */
@Composable
fun SettingsHubScreen(permissions: Collection<String>, writable: Boolean, onOpen: (String) -> Unit, onBack: () -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    BackHandler(onBack = onBack)
    val tiles = SettingsHub.visible(permissions, writable)
    // resolve the texts first, so the search can read them
    val texts = tiles.associate { t ->
        val (title, desc) = tileText(t.key)
        t.key to (stringResource(title) to stringResource(desc))
    }
    val shown = tiles.filter { t -> texts.getValue(t.key).let { SettingsHub.matches(query, it.first, it.second) } }
    val c = At.colors
    Column(
        Modifier
            .fillMaxSize()
            .background(c.background)
            .safeDrawingPadding()
            .verticalScroll(rememberScrollState())
            .padding(bottom = 24.dp)
    ) {
        AtTopBar(stringResource(S.string.more_settings), onBack = onBack)
        Column(Modifier.padding(horizontal = AtSpace.screen), verticalArrangement = Arrangement.spacedBy(AtSpace.gap)) {
            AtSearchField(query, {
                query = it.take(40)
            }, stringResource(S.string.hub_search), Modifier.border(1.dp, c.outline, AtShape.control))
            if (shown.isEmpty()) EmptyState(stringResource(S.string.hub_nothing), icon = AtIcons.Search)
            SettingsHub.sections.forEach { sec ->
                val inSection = shown.filter { it.section == sec }
                if (inSection.isNotEmpty()) {
                    val tone = sectionTone(sec)
                    CapText(stringResource(section(sec)), Modifier.padding(start = 4.dp, top = 8.dp))
                    RowGroup(
                        rows = inSection.map<HubTile, @Composable () -> Unit> { t ->
                            {
                                val (title, desc) = texts.getValue(t.key)
                                NavRow(
                                    title,
                                    subtitle = desc,
                                    badge = title.take(1).uppercase(),
                                    tone = tone,
                                    onClick = { onOpen(t.key) }
                                )
                            }
                        }
                    )
                }
            }
        }
    }
}
