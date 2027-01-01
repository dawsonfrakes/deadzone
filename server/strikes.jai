// Authority for swings, arrows, burning and gas. Loaded by server.jai.
// combat.punch. The camera ray starts beside the hands and the struck point
// must lie within 1.5 m of them with nothing between.
strike_land :: (id:u32,peer:*Net_Peer) {
    f:=*peer.fighter; ray:=sight_ray(f,*peer.player);
    sy:=car_sin(ray.yaw); cy:=car_cos(ray.yaw); sp:=car_sin(ray.pitch); cp:=car_cos(ray.pitch);
    dir:V3=.[-sy*cp,sp,-cy*cp];
    ahead:=prop_dot(prop_sub(ray.hand,ray.cam),dir);
    start:=prop_add(ray.cam,dir,car_max(0,ahead-0.08));
    d:=prop_add(.[0,0,0],dir,MELEE_REACH+0.08);
    span:=MELEE_REACH+0.08; victim,region,far:=hit_nearest(id,start,dir,span,span,0.065,0,0,false,true);
    hit:*Net_Peer; first:=far/span; if victim hit=*server_peers[victim-1];
    if hit {
        at:=prop_add(start,d,first); reach:=prop_sub(at,ray.hand);
        if prop_dot(reach,reach)<=MELEE_REACH*MELEE_REACH && strike_clear(ray.cam,at) && strike_clear(ray.hand,at) {
            weapon:u32; if !f.holstered weapon=gun_number(f.slot);
            was:=hit.fighter.hp; armor:=hit.fighter.vest; fighter_hit(*hit.fighter,weapon,region,0);
            hurt_from(*hit.fighter,peer.player.x-hit.player.x,peer.player.z-hit.player.z,was-hit.fighter.hp);
            round_harm(cast(u32)(hit-server_peers.data)+1,id,was-hit.fighter.hp,true);
            // The knuckles still land on a vest. Its own cue plays on top.
            who:=cast(u8)(hit-server_peers.data+1); flags:u8=1; if region==2 flags|=8; if region==2 || armor<=0 flags|=4;
            sound_push(.{at[0],at[1],at[2],0,SOUND_CONTACT,cast(u8)f.strike,flags,cast(u8)id,who,.[cast(s8)(127*sy),0,cast(s8)(127*cy)],0});
            if !(flags&4) sound_push(.{at[0],at[1],at[2],0,SOUND_HIT,ifx hit.fighter.vest>0 then cast(u8)2 else cast(u8)5,16,cast(u8)id,who,.[0,0,0],0});
            if hit.fighter.hp<=0 {
                f.kills+=1; cause:u32=CAUSE_PUNCH; if weapon cause=round_weapon_cause[weapon-1];
                round_blame(cast(u32)(hit-server_peers.data)+1,id,cause); round_head[hit-server_peers.data]=region==2;
            }
            return;
        }
    }
    roof,where:=strike_skylight(ray,dir,ahead); if roof>=0 { strike_break(roof,where); return; }
    // Only the first pane breaks, and only within reach of the hands.
    delta:=prop_add(.[0,0,0],dir,car_max(0,ahead)+MELEE_REACH);
    limit:=frag_trace(ray.cam,delta);
    panel,t,a,b:=solid_panel_hit(ray.cam,delta,1);
    if panel<0 || t>limit+0.0001 { strike_surface(id,f,ray,dir); return; }
    p:=*solid_panels[panel]; point:=prop_add(ray.cam,delta,t); reach:=prop_sub(point,ray.hand);
    if net_breaks[p.key] || !panel_glass(p,a,b) { strike_surface(id,f,ray,dir); return; }
    if prop_dot(reach,reach)>MELEE_REACH*MELEE_REACH || !strike_clear(ray.hand,prop_add(point,dir,-0.02)) return;
    strike_break(panel,point);
}
// A pane in a roof lies at the feet, which is the whole reach of a standing
// body's hands. So whoever looks down at one breaks it when any part of it is
// this close to the hands, up to a meter beside the feet. The crosshair still
// has to be on it with nothing between.
SKYLIGHT_REACH :: 1.8;
strike_skylight :: (ray:Shot_Ray,dir:V3,ahead:float)->int,V3 {
    none:V3; if dir[1]>=0 return -1,none;
    delta:=prop_add(.[0,0,0],dir,car_max(0,ahead)+MELEE_REACH+2.6);
    panel,t:=solid_panel_hit(ray.cam,delta,1); if panel<0 return -1,none;
    p:=*solid_panels[panel]; if !p.roof || net_breaks[p.key] return -1,none;
    limit:=frag_trace(ray.cam,delta); if t>limit+0.0001 return -1,none;
    from:=prop_sub(ray.hand,p.base); a:=car_range(prop_dot(from,p.u),0,p.width); b:=car_range(prop_dot(from,p.v),0,p.height);
    away:=prop_sub(from,prop_add(prop_add(.[0,0,0],p.u,a),p.v,b)); if prop_dot(away,away)>SKYLIGHT_REACH*SKYLIGHT_REACH return -1,none;
    point:=prop_add(ray.cam,delta,t); if !strike_clear(ray.hand,prop_add(point,dir,-0.02)) return -1,none;
    return panel,point;
}
strike_break :: (panel:int,point:V3) {
    p:=*solid_panels[panel]; e:Break_Event;
    e.key=p.key;
    e.cause=1; e.x=point[0]; e.y=point[1]; e.z=point[2];
    if !net_break_append(e) assert(false,"Invalid pane contact");
}
// town.punch on anything that does not break: its sound and dust.
strike_surface :: (id:u32,f:*Fighter,ray:Shot_Ray,dir:V3) {
    delta:=prop_add(.[0,0,0],dir,MELEE_REACH+2.6);
    q:Prop_Scan; q.origin=ray.cam; q.delta=delta; prop_scan(*q); prop_clear();
    t,panel:=prop_panels(ray.cam,delta,q.limit,true);
    land:=surface_ray(ray.cam,delta,false); open:=land.found && cast(float)land.t<t-0.0001; if open { t=cast(float)land.t; panel=-1; q.owner=0; } // bare terrain
    side:V3; body:=chassis_contact(ray.cam,delta,*side); car:=body<t; if car t=body; if t>=1 return;
    at:=prop_add(ray.cam,delta,t); reach:=prop_sub(at,ray.hand);
    if prop_dot(reach,reach)>MELEE_REACH*MELEE_REACH || !strike_clear(ray.hand,prop_add(at,dir,-0.02)) return;
    tag:=13; normal:V3=.[-dir[0],-dir[1],-dir[2]];
    if !car {
        if panel>=0 tag=ifx solid_panels[panel].metal then 5 else 4;
        else if q.owner && q.owner<=PLACEMENT_LIMIT && cover_table.kind[q.owner-1] {
            key:=q.owner-1; if cover_table.kind[key]==1 && cover_table.porous[key] { prop_hit(key,100,at,1); return; } // a church window
            tag=1; if cover_table.kind[key]==1 && fixed_props[fixed_lookup[key]-1].barrel tag=5;
        } else tag,normal=contact_surface(at,dir);
    }
    if !tag return;
    n:[3]s8; for k:0..2 n[k]=cast(s8)(normal[k]*127); flags:u8; if !f.holstered flags=2;
    sound_push(.{at[0],at[1],at[2],0,SOUND_CONTACT,cast(u8)tag,flags,cast(u8)id,0,n,0});
}
strike_clear :: (from:V3,to:V3)->bool { t:=frag_trace(from,prop_sub(to,from),true); return t>=1; }
// vehiclehealth.arrowBurst. The charge does all of an explosive arrow's work.
arrow_burst :: (at:V3,r:*Flying_Round) {
    v:=frag_unit(.[r.vx,r.vy,r.vz]);
    prop_blast(prop_add(at,v,-0.1),75,by=blame_shot(r));
}
in_water :: (p:*Walker)->bool { return p.y<=0.1 && blast_surface(.[p.x,p.ground,p.z])==3; }
frag_burst :: (at:V3,owner:u32) { prop_blast(at,100,by=blame(owner,CAUSE_FRAG)); }
Fire_From :: struct { owner,cause:u32; }
fire_from:[NET_SLOTS]Fire_From; // who lit each burning player
bleed_from:[NET_SLOTS]Fire_From; // whose shot last hit each bleeding player
// ordnance.step runs the wearers' fires before it moves any item. The original
// took 7 after 3, 6 and 9 seconds, which felt like no damage to the owner. The
// same 21 now go one by one for as long as somebody burns, wherever they stand.
BURN_TICKS :: 28;
fire_clock :: () {
    for *peer:server_peers {
        f:=*peer.fighter;
        if !peer.session continue;
        if !f.fire_ticks continue;
        if f.hp<=0 || f.god || in_water(*peer.player) { f.fire_ticks=0; continue; }
        f.fire_ticks-=1;
        if (600-f.fire_ticks)%BURN_TICKS==0 { round_harm(cast(u32)it_index+1,fire_from[it_index].owner,car_min(f.hp,1)); f.hp=car_max(0,f.hp-1); if f.hp<=0 { f.fire_ticks=0; lit:=fire_from[it_index]; round_credit(cast(u32)it_index+1,lit.owner,lit.cause); } }
    }
}

// The flames follow the connected dry floor out from the bottle in half-metre
// steps, as in game/blastsurface.lua. Heights are cached for each fire.
FIRE_SPAN :: 11;
Fire_Floor :: struct {
    known:bool; dry:bool; base:float;
    state:[2*FIRE_SPAN+1][2*FIRE_SPAN+1]u8; // 1 supported, 2 gap
    height:[2*FIRE_SPAN+1][2*FIRE_SPAN+1]float;
}
fire_floors:[64]Fire_Floor;
floor_under :: (at:V3,drop:float)->bool,float {
    t:=frag_trace(at,.[0,-drop,0],true);
    return t<1,at[1]-drop*t;
}
fire_open :: (g:*Fire_Floor,a:*Frag_State) {
    g.known=true; g.dry=false;
    for *row:g.state for *s:row.* s.*=0;
    found,y:=floor_under(.[a.x,a.y+0.02,a.z],2.02);
    if !found || blast_surface(.[a.x,y,a.z])==3 return;
    g.dry=true; g.base=y;
    g.state[FIRE_SPAN][FIRE_SPAN]=1; g.height[FIRE_SPAN][FIRE_SPAN]=0;
}
fire_node :: (g:*Fire_Floor,a:*Frag_State,i:int,j:int)->bool,float {
    if i< -FIRE_SPAN || i>FIRE_SPAN || j< -FIRE_SPAN || j>FIRE_SPAN return false,0;
    s:=*g.state[i+FIRE_SPAN][j+FIRE_SPAN]; h:=*g.height[i+FIRE_SPAN][j+FIRE_SPAN];
    if !s.* {
        s.*=2;
        n:=i; if n<0 n= -n; m:=j; if m<0 m= -m; if m>n n=m;
        u:=fire_round(i,n); v:=fire_round(j,n);
        ok,prev:=fire_node(g,a,u,v);
        if ok {
            x:=a.x+0.5*cast(float)i; z:=a.z+0.5*cast(float)j;
            found,y:=floor_under(.[x,g.base+prev+0.36,z],0.72);
            if found && blast_surface(.[x,y,z])!=3 &&
               strike_clear(.[a.x+0.5*cast(float)u,g.base+prev+0.2,a.z+0.5*cast(float)v],.[x,y+0.2,z]) { s.*=1; h.*=y-g.base; }
        }
    }
    return s.*==1,h.*;
}
// floor(i-i/n+.5) in whole numbers.
fire_round :: (i:int,n:int)->int {
    top:=2*(i*n-i)+n; d:=2*n;
    if top>=0 return top/d;
    return -((-top+d-1)/d);
}
fire_height :: (g:*Fire_Floor,a:*Frag_State,x:float,z:float)->bool,float {
    i:=grid(2*x,1); j:=grid(2*z,1);
    u:=2*x-cast(float)i; v:=2*z-cast(float)j;
    p,ph:=fire_node(g,a,i,j); q,qh:=fire_node(g,a,i+1,j); r,rh:=fire_node(g,a,i,j+1); s,sh:=fire_node(g,a,i+1,j+1);
    if p && q && r && s return true,(ph+(qh-ph)*u)*(1-v)+(rh+(sh-rh)*u)*v;
    if u>=0.5 i+=1;
    if v>=0.5 j+=1;
    ok,h:=fire_node(g,a,i,j); return ok,h;
}
fire_expose :: (g:*Fire_Floor,a:*Frag_State) {
    if a.age>=900 return;
    if !g.known fire_open(g,a);
    if blast_surface(.[a.x,a.y,a.z])==3 return;
    fire_props(a);
    if a.age>0 && !g.dry return;
    for *peer:server_peers {
        f:=*peer.fighter; p:=*peer.player;
        if !peer.session || f.hp<=0 || f.fire_ticks continue;
        x:=p.x-a.x; z:=p.z-a.z; feet:=p.ground+p.y; d2:=x*x+z*z;
        if d2>25 || in_water(p) continue;
        burn:=!a.age && d2+(feet-a.y)*(feet-a.y)<=25;
        if !burn && g.dry { ok,h:=fire_height(g,a,x,z); burn=ok && walk_abs(feet-g.base-h)<=0.35; }
        if burn { f.fire_ticks=600; fire_from[it_index]=.{a.owner,CAUSE_FIRE}; }
    }
}
// Wooden fences and tents that the bottle touches lose ten points a second.
fire_props :: (a:*Frag_State) {
    if !a.age || a.age%60!=0 return;
    q:Prop_Scan; q.origin=.[a.x,a.y,a.z]; q.blast=true;
    prop_scan(*q); first:=net_break_count;
    for i:0..prop_count-1 {
        key:=prop_keys[i]; kind:=cover_table.kind[key];
        if (kind==3 || kind==4) && prop_nearest[key]<=0.06*0.06 prop_hit(key,10,q.origin,1);
    }
    prop_clear(); prop_detonate(first);
}
// No mask helps. Respirators are only a look.
gas_breathe :: (a:*Frag_State) {
    if !a.age || a.age%60!=0 return;
    for *peer:server_peers {
        f:=*peer.fighter; p:=*peer.player;
        if !peer.session || f.hp<=0 || f.god continue;
        d:V3=.[p.x-a.x,p.ground+p.y-a.y,p.z-a.z];
        if prop_dot(d,d)>49 continue;
        round_harm(cast(u32)it_index+1,a.owner,car_min(f.hp,5)); f.hp=car_max(0,f.hp-5); if f.hp>0 { f.cough=72; if !f.cough_time f.cough_time=1; } else round_credit(cast(u32)it_index+1,a.owner,CAUSE_FUMES);
    }
}
