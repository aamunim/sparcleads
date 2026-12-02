package com.sparcleads.atracker.feature.leads

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.sparcleads.atracker.core.data.LeadRepository
import java.time.ZoneId

/**
 * The leads area: list → lead page → add / edit (§2.4, §2.8, §2.10). A small back stack of
 * "list", "lead/<id>", "edit/<id>" and "edit/new" entries, kept across rotation.
 */
@Composable
fun LeadsRoot(
    repo: LeadRepository,
    institutionId: String,
    me: String?,
    timeZone: String,
    canAdd: Boolean,
    canSeeOthers: Boolean,
    start: String = "list",
    onExit: () -> Unit
) {
    var stack by rememberSaveable { mutableStateOf(listOf(start)) }
    var boardAllowed by remember { mutableStateOf(false) }
    LaunchedEffect(institutionId) { boardAllowed = repo.canUseBoard().getOrDefault(false) }
    val zone = runCatching { ZoneId.of(timeZone) }.getOrDefault(ZoneId.of("Asia/Dhaka"))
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
            board = if (boardAllowed) {
                {
                    val board: BoardViewModel = viewModel(key = "board-$institutionId", factory = BoardViewModel.factory(repo, me))
                    BoardView(board, listState.lookups, listState.query, zone, onOpen = { push("lead/$it") })
                }
            } else {
                null
            }
        )
        top == "calls" -> {
            val calls: DueCallsViewModel = viewModel(key = "calls-$institutionId", factory = DueCallsViewModel.factory(repo))
            DueCallsScreen(calls, listState.lookups, zone, canSeeOthers, onOpen = { push("lead/$it") }, onBack = { pop() })
        }
        top.startsWith("lead/") -> {
            val id = top.removePrefix("lead/")
            val starred = listState.rows.firstOrNull { it.id == id }?.starred ?: false
            val page: LeadPageViewModel = viewModel(key = "lead-$id", factory = LeadPageViewModel.factory(repo, id, starred))
            LeadPageScreen(
                vm = page,
                lookups = listState.lookups,
                zone = zone,
                onEdit = { push("edit/$id") },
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
