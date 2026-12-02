package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.DupLead
import java.time.ZoneId

/**
 * The leads area: list → lead page → add / edit (§2.4, §2.8, §2.10), and hand overs (§2.16).
 * A small back stack of "list", "lead/<id>", "leaddial/<id>", "edit/<id>", "edit/new",
 * "give/<id>", "handover/<id>", "handovers", "visits", "import", "export", "bank", "assignment", "calendar", "notnow", "notnowsettings", "deleted" and "changes" entries, kept across rotation.
 */
@Composable
fun LeadsRoot(
    repo: LeadRepository,
    institutionId: String,
    me: String?,
    timeZone: String,
    canAdd: Boolean,
    canSeeOthers: Boolean,
    canMerge: Boolean = false,
    canHandOver: Boolean = false,
    canImport: Boolean = false,
    canExport: Boolean = false,
    canBank: Boolean = false,
    canConfigAssignment: Boolean = false,
    canRestore: Boolean = false,
    canSeeChanges: Boolean = false,
    canConfigCalendar: Boolean = false,
    start: String = "list",
    onExit: () -> Unit
) {
    var stack by rememberSaveable { mutableStateOf(listOf(start)) }
    var boardAllowed by remember { mutableStateOf(false) }
    // the leads of an open merge screen (kept in memory; a rotation goes back to the list)
    var mergeLeads by remember { mutableStateOf<List<DupLead>>(emptyList()) }
    // the name shown on the Give-to screen
    var giveName by rememberSaveable { mutableStateOf("") }
    // the marked leads given to someone from the list (kept in memory)
    var giveIds by remember { mutableStateOf<List<String>>(emptyList()) }
    val context = LocalContext.current
    LaunchedEffect(institutionId) { boardAllowed = repo.canUseBoard().getOrDefault(false) }
    val zone = runCatching { ZoneId.of(timeZone) }.getOrDefault(ZoneId.of("Asia/Dhaka"))
    LaunchedEffect(institutionId) { refreshOfficeDays(repo, zone) }
    fun push(entry: String) {
        stack = stack + entry
    }
    fun pop() {
        if (stack.size <= 1) onExit() else stack = stack.dropLast(1)
    }
    fun replaceTop(entry: String) {
        stack = stack.dropLast(1) + entry
    }

    val list: LeadsViewModel = viewModel(key = "leads-$institutionId", factory = LeadsViewModel.factory(repo, me))
    val listState by list.state.collectAsStateWithLifecycle()
    val top = stack.last()
    when {
        top == "list" -> LeadsScreen(
            vm = list,
            zone = zone,
            canAdd = canAdd,
            onOpen = { push("lead/$it") },
            onAdd = { push("edit/new") },
            onBack = onExit,
            onDuplicates = if (canMerge) {
                { push("dups") }
            } else {
                null
            },
            onHandovers = { push("handovers") },
            bulk = { ids, clear ->
                BulkBar(
                    repo = repo,
                    ids = ids,
                    lookups = listState.lookups,
                    zone = zone,
                    prefsKey = "$institutionId:${me.orEmpty()}",
                    canDelete = canRestore,
                    onGive = if (canHandOver) {
                        {
                            giveIds = ids
                            giveName = context.getString(S.string.share_n_leads, ids.size)
                            clear()
                            push("givemany")
                        }
                    } else {
                        null
                    },
                    onDone = { msg ->
                        Toast.makeText(context, msg, Toast.LENGTH_LONG).show()
                        clear()
                        list.refresh()
                    }
                )
            },
            board = if (boardAllowed) {
                {
                    val board: BoardViewModel = viewModel(key = "board-$institutionId", factory = BoardViewModel.factory(repo, me))
                    BoardView(board, listState.lookups, listState.query, zone, onOpen = { push("lead/$it") })
                }
            } else {
                null
            }
        )
        top == "dups" -> DuplicatesScreen(
            repo = repo,
            onOpen = { push("lead/$it") },
            onMerge = { group ->
                mergeLeads = group
                push("merge")
            },
            onBack = { pop() }
        )
        top == "merge" -> if (mergeLeads.size < 2) {
            // nothing to merge (e.g. after a rotation): back to where we came from
            LaunchedEffect(Unit) { pop() }
        } else {
            MergeScreen(repo, mergeLeads, onMerged = { main ->
                list.refresh()
                replaceTop("lead/$main")
            }, onBack = { pop() })
        }
        top == "calls" -> {
            val calls: DueCallsViewModel = viewModel(key = "calls-$institutionId", factory = DueCallsViewModel.factory(repo))
            DueCallsScreen(calls, listState.lookups, zone, canSeeOthers, onOpen = { push("lead/$it") }, onBack = { pop() })
        }
        top == "import" && canImport -> ImportScreen(repo, listState.lookups, onBack = {
            list.refresh()
            pop()
        })
        top == "deleted" && canRestore -> DeletedLeadsScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
        top == "changes" && canSeeChanges -> ChangeLogScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
        top == "whatsapp" -> WhatsAppScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
        top == "templates" -> TemplatesScreen(repo, listState.lookups, onBack = { pop() })
        top == "notnow" -> NotNowReportScreen(
            repo,
            zone,
            canConfigure = canConfigCalendar,
            onOpen = { push("lead/$it") },
            onSettings = { push("notnowsettings") },
            onBack = { pop() }
        )
        top == "notnowsettings" && canConfigCalendar -> NotNowSettingsScreen(repo, onBack = { pop() })
        top == "calendar" && canConfigCalendar -> CalendarSettingsScreen(repo, zone, onBack = { pop() })
        top == "assignment" && canConfigAssignment -> AssignmentSettingsScreen(repo, onBack = { pop() })
        top == "bank" && canBank -> BankScreen(repo, listState.lookups, onOpenLead = { push("lead/$it") }, onBack = { pop() })
        top == "export" && canExport -> ExportScreen(repo, listState.lookups, zone, onBack = { pop() })
        top == "visits" -> TodayVisitsScreen(repo, zone, onOpen = { push("lead/$it") }, onBack = { pop() })
        top == "handovers" -> HandoversScreen(repo, zone, onOpen = { push("handover/$it") }, onBack = { pop() })
        top.startsWith("handover/") -> HandoverScreen(
            repo = repo,
            id = top.removePrefix("handover/"),
            zone = zone,
            onOpenLead = { leadId, dial -> push(if (dial) "leaddial/$leadId" else "lead/$leadId") },
            onBack = { pop() }
        )
        top == "givemany" -> if (giveIds.isEmpty()) {
            LaunchedEffect(Unit) { pop() }
        } else {
            GiveToScreen(
                repo = repo,
                leadIds = giveIds,
                leadName = giveName,
                zone = zone,
                onDone = {
                    list.refresh()
                    pop()
                },
                onBack = { pop() }
            )
        }
        top.startsWith("give/") -> GiveToScreen(
            repo = repo,
            leadIds = listOf(top.removePrefix("give/")),
            leadName = giveName,
            zone = zone,
            onDone = {
                list.refresh()
                pop()
            },
            onBack = { pop() }
        )
        top.startsWith("lead/") || top.startsWith("leaddial/") -> {
            val id = top.substringAfter("/")
            val starred = listState.rows.firstOrNull { it.id == id }?.starred ?: false
            val page: LeadPageViewModel = viewModel(key = "lead-$id", factory = LeadPageViewModel.factory(repo, id, starred))
            LeadPageScreen(
                vm = page,
                lookups = listState.lookups,
                zone = zone,
                onEdit = { push("edit/$id") },
                onMerge = if (canMerge) {
                    { group ->
                        mergeLeads = group
                        push("merge")
                    }
                } else {
                    null
                },
                onGiveTo = if (canHandOver) {
                    { name ->
                        giveName = name
                        push("give/$id")
                    }
                } else {
                    null
                },
                canBank = canBank,
                autoDial = top.startsWith("leaddial/"),
                handovers = { leadId -> LeadHandoverCard(repo, leadId, zone, onOpen = { push("handover/$it") }) },
                contact = { l -> ContactBar(repo, l, zone, "$institutionId:${me.orEmpty()}", onLogged = { page.refresh() }) },
                onBack = {
                    list.refresh()
                    pop()
                }
            )
        }
        top.startsWith("edit/") -> {
            val id = top.removePrefix("edit/").takeIf { it != "new" }
            val edit: LeadEditViewModel = viewModel(key = "edit-$top-${stack.size}", factory = LeadEditViewModel.factory(repo, id, null))
            LeadEditScreen(
                vm = edit,
                isNew = id == null,
                onSaved = { saved ->
                    list.refresh()
                    // "Save lead" replaces the form with the new lead's page; an edit goes back
                    if (id == null) replaceTop("lead/$saved") else pop()
                },
                onOpenLead = { other -> replaceTop("lead/$other") },
                onBack = { pop() }
            )
        }
    }
}
