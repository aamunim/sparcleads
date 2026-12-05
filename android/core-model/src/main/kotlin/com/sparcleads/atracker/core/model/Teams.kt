package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A current member of a team (Settings → Teams). */
@Serializable
data class TeamMember(@SerialName("user_id") val userId: String, val name: String = "", val since: String? = null)

/** A team with one Team Leader; a person is in at most one team at a time (§4.8.1). */
@Serializable
data class Team(
    val id: String,
    val name: String = "",
    @SerialName("leader_id") val leaderId: String = "",
    @SerialName("leader_name") val leaderName: String? = null,
    @SerialName("branch_id") val branchId: String? = null,
    @SerialName("branch_name") val branchName: String? = null,
    val archived: Boolean = false,
    val members: List<TeamMember> = emptyList()
)

/** Someone who can be put in a team, and whether they can lead one. */
@Serializable
data class TeamPick(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    @SerialName("can_lead") val canLead: Boolean = false,
    @SerialName("team_id") val teamId: String? = null
)

/** `teams_list`. */
@Serializable
data class TeamList(
    @SerialName("can_manage") val canManage: Boolean = false,
    val people: List<TeamPick>? = null,
    val teams: List<Team> = emptyList()
)
