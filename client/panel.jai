//
// The panel of the match, see shared/panel.jai. Its buttons type the commands of server/panel.jai.
//

panel_open:   bool;
panel_click:  bool;                    // pressed since the last picture
panel_shown:  u32;                     // the match it has opened for by itself
panel_first:  int;                     // the top row of the list
panel_who:    int = -1;                // whom the buttons for teams move, -1 for oneself
panel_sure:   int = -1; panel_sure_until: float64; // whom a second click removes
panel_mine :: ()->bool { return set_has(*told_panel.admins,me); }
panel_ask  :: (line:string) { run_command(line); ui_play(.SELECT); }

// Once for each picture. True while it is open
panel_input :: ()->bool {
    p:=*told_panel; early:=net_round.active && net_round.phase<ROUND_LIVE;
    if panel_shown!=news_serial && early && p.by_hand { panel_shown=news_serial; if panel_mine() && !p.going { panel_open=true; inv_open=false; map_open=false; } }
    if action_pressed(.PANEL) { panel_open=!panel_open; if panel_open { if inv_open inv_close(); map_open=false; } ui_play(.MENU); }
    else if panel_open && (key_pressed("Escape") || action_pressed(.INVENTORY)) { panel_open=false; ui_play(.CLOSE); }
    if !panel_open { panel_click=false; panel_who= -1; return false; }
    if action_pressed(.FIRE) panel_click=true;
    if mouse.wheel!=0 panel_first+=ifx mouse.wheel>0 then -2 else 2;
    return true;
}

panel_button :: (text:string,x:float,y:float,w:float,h:float,on:=false,can:=true,strong:=false)->bool {
    a:=(mouse.position.x-ui_x)/ui_scale; b:=(mouse.position.y-ui_y)/ui_scale; over:=can && a>=x && a<x+w && b>=y && b<y+h; fade:=ifx can then 1.0 else 0.35;
    back:=faint(CREAM,0.09*fade); if on back=faint(ROAD,0.9*fade); else if strong back=faint(GREEN,0.85*fade);
    box(x,y,w,h,back); if over frame_box(x,y,w,h,2,CREAM);
    size:=min(20,h*0.5);
    if on || strong { // dark letters, which need no shadow
        wide:=word_width(text,size); if wide>w-12 { size*=(w-12)/wide; wide=w-12; }
        draw_text(text,ui_x+(x+(w-wide)*0.5)*ui_scale,ui_y+(y+h*0.5+1-size*0.36)*ui_scale,size*ui_scale,faint(INK,max(0.6,fade)));
    } else word(text,x+w*0.5,y+h*0.5+1,size,faint(CREAM,fade),0.5,w-12);
    return over && panel_click;
}
panel_head :: (text:string,x:float,y:float) { word(text,x,y,15,FADED); }

PANEL_KINDS :: string.["SOLO","DUOS","THREES","TRAINING","FREEPLAY"];
PANEL_BOTS  :: int.[0,10,30,60,100,189];
PANEL_ROWS  :: 13;
panel_draw :: () {
    if !panel_open return; p:=*told_panel; mine:=panel_mine(); early:=net_round.active && net_round.phase<ROUND_LIVE && p.kind<PANEL_TRAINING;
    ui_space(1,0,0); box(0,0,screen.x,screen.y,.{0.02,0.04,0.05,0.45}); ui_part(0.5,0.5); card(-660,-400,1320,800,0.95);
    word("THE MATCH",-624,-352,36); word(tprint("% closes it",key_for("PANEL")),624,-350,16,FADED,1);

    // Left: the match
    x: float = -624; y: float = -296;
    panel_head("KIND",x,y); y+=16; kinds:=PANEL_KINDS;
    for kinds if panel_button(it,x+cast(float)it_index*112,y,104,42,p.kind==cast(u32)it_index+1,mine) panel_ask(tprint("panel_kind %",it_index+1));
    y+=74; panel_head("BOTS",x,y); y+=16; n:=cast(int)p.bots; can:=mine && p.kind<PANEL_TRAINING; steps:=int.[-10,-1,1,10]; names:=string.["-10","-1","+1","+10"];
    for steps if panel_button(names[it_index],x+(ifx it_index<2 then cast(float)it_index*68 else 288+cast(float)it_index*68),y,60,42,false,can) panel_ask(tprint("panel_bot_count %",clamp(n+it,0,189)));
    word(tprint("%",n),x+276,y+22,32,ifx can then CREAM else FADED,0.5); y+=50; most:=PANEL_BOTS;
    for most { name:=tprint("%",it); if it==0 name="NONE"; if it==189 name="FULL"; if panel_button(name,x+cast(float)it_index*93,y,85,36,n==it,can) panel_ask(tprint("panel_bot_count %",it)); }
    y+=68; panel_head(ifx p.kind==2 || p.kind==3 then "TEAMS" else "TEAMS, IN DUOS AND THREES",x,y); y+=16; sides:=mine && early && net_round.size>1; names2:=string.["EVERYBODY ALONE","FILL IN ORDER","MIX THEM"];
    for names2 if panel_button(it,x+cast(float)it_index*187,y,178,42,false,sides) panel_ask(tprint("panel_teams %",it_index));
    y+=74; panel_head("IT STARTS",x,y); y+=16;
    if panel_button("WHEN AN ADMIN SAYS SO",x,y,272,42,p.by_hand,can) panel_ask("panel_by_hand true");
    if panel_button("BY ITSELF",x+280,y,272,42,!p.by_hand,can) panel_ask("panel_by_hand false");
    y+=74; panel_head("YOU",x,y); y+=16; watching:=set_has(*p.watchers,me);
    if panel_button("PLAY",x,y,272,42,!watching) && watching panel_ask(tprint("panel_watch % false",me));
    if panel_button("ONLY WATCH",x+280,y,272,42,watching) && !watching panel_ask(tprint("panel_watch % true",me));
    y=296; say:="";
    if p.kind>=PANEL_TRAINING say="Everybody drops in and out as they like";
    else if early {
        if p.by_hand && !p.going { if mine { if panel_button("START THE MATCH",x,y,552,64,false,true,true) panel_ask("panel_start true"); } else say="Waiting for an admin to start the match"; }
        else if p.by_hand && mine { if panel_button(ifx net_round.countdown>0 then tprint("STOP THE COUNTDOWN   %",net_round.countdown) else "STOP",x,y,552,64,true) panel_ask("panel_start false"); }
        else if net_round.countdown>0 say=tprint("The match starts in %",net_round.countdown); else say="Waiting for more people";
    } else if mine { if panel_button("BACK TO THE AIRFIELD",x,y,552,64,true) panel_ask("panel_again"); } else say="The match is on. Who comes now watches until the next";
    if say.count word(say,x,y+32,20,FADED,0,552);

    // Right: the people
    x= -24; y= -296; list:[NET_SLOTS]int; count:=0; for *players if it.connected { list[count]=it_index; count+=1; }
    if panel_who>=0 && (!players[panel_who].connected || !mine) panel_who= -1;
    moved:=ifx panel_who>=0 then panel_who else me; panel_first=clamp(panel_first,0,max(0,count-PANEL_ROWS));
    panel_head(tprint("PEOPLE  %",count),x,y); if mine && early && net_round.size>1 word("Click a name, then the team they go to",624,y,15,FADED,1); y+=16;
    if p.kind<PANEL_TRAINING && net_round.phase<ROUND_LIVE { bots:=cast(int)net_round.remain; for *players if it.connected && p.places[it_index] bots-=1; if bots>0 word(tprint("and % bots",bots),110,-296,15,FADED); }
    my_team:u32; if p.places[moved] my_team=net_round_players[p.places[moved]-1].team;
    for row:0..min(count,PANEL_ROWS)-1 {
        who:=list[panel_first+row]; seat:=cast(int)p.places[who]; q:Round_Player; if seat q=net_round_players[seat-1]; h: float = 44;
        box(x,y,648,h-4,faint(CREAM,ifx who==moved && panel_who>=0 then 0.22 else 0.06));
        if q.team box(x,y,6,h-4,hex_color(team_color(q.color)));
        if mine && early && seat && panel_button("",x,y,240,h-4) { panel_who=ifx panel_who==who || who==me then -1 else who; ui_play(.TAB); }
        word(text_of(players[who].name),x+18,y+21,20,ifx who==me then ROAD else CREAM,0,150);
        tag:=""; if set_has(*p.watchers,who) tag="watches"; else if !seat tag="next match"; else if q.team && net_round.size>1 tag=tprint("team %",q.team); word(tag,x+232,y+21,14,FADED,1);
        at:=x+644;
        if mine && who!=me {
            sure:=panel_sure==who && time<panel_sure_until; at-=92; if panel_button(ifx sure then "SURE?" else "REMOVE",at,y+4,88,h-12,sure) { if sure { panel_ask(tprint("panel_remove %",who)); panel_sure= -1; } else { panel_sure=who; panel_sure_until=time+3; } }
        }
        if mine { is:=set_has(*p.admins,who); at-=78; if panel_button("ADMIN",at,y+4,74,h-12,is,who!=me) panel_ask(tprint("panel_admin % %",who,!is)); off:=set_has(*p.watchers,who); at-=78; if who!=me && panel_button("WATCH",at,y+4,74,h-12,off) panel_ask(tprint("panel_watch % %",who,!off)); }
        else if set_has(*p.admins,who) word("ADMIN",at-10,y+21,14,ROAD,1);
        if early && net_round.size>1 && seat && p.places[moved] {
            at= x+244;
            if who==moved { if panel_button("LEAVE",at,y+4,96,h-12) panel_ask(tprint("panel_team %",who)); }
            else if q.team!=my_team { if panel_button(ifx moved==me then "JOIN" else "PUT HERE",at,y+4,96,h-12) { panel_ask(tprint("panel_team % %",moved,who)); panel_who= -1; } }
            else word("same team",at+48,y+21,14,GREEN,0.5);
        }
        y+=h;
    }
    if count>PANEL_ROWS word(tprint("% to % of %, the wheel moves the list",panel_first+1,panel_first+PANEL_ROWS,count),x,y+14,14,FADED);
    panel_click=false;
}
