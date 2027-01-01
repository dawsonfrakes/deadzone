//
// The panel: what whoever runs the server, and the admins they name, choose for the match. Everybody may look at it, pick
// a team of their own and ask to only watch. server/panel.jai does it, and client/panel.jai shows it.
//
// People are counted here as the engine does, by `who`, because somebody who only watches has no place in the match.
//

Told_Panel :: struct {
    kind:u32;                       // 1 to 3 are the size of a team, 4 is Training and 5 is FREEPLAY
    bots:u32;                       // that are wanted for the next match
    by_hand:bool;                   // an admin is here, and the match waits for them
    going:bool;                     // it does not wait any more
    rest:u32;                       // seconds until a match among bots alone ends, 0 if it does not
    admins,watchers,roam:Net_Set;   // roam: who may fly about while watching
    places:[NET_SLOTS]u8;           // in the match, 0 for none
}
told_panel:Told_Panel; @Networked
PANEL_TRAINING :: 4; PANEL_FREEPLAY :: 5;
