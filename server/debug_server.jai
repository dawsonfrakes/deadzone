// The commands of whoever runs the server.

debug_dummy:[NET_SLOTS]u32; // who placed it
debug_dummy_session:[NET_SLOTS]u64;
debug_seen:[NET_SLOTS]u64; // the session that asked to see everybody
debug_allowed :: (peer:*Net_Peer,what:Debug_Command)->bool {
    return peer.who>=0 && runs_server(peer.who);
}
debug_place :: (key:u32,n:u32,x:float,z:float,level:float,yaw:float)->bool {
    slot:=loot_free(); if slot<0 return false;
    loot_publish(slot,.{x,net_floor(x,z,level)+0.003,z,yaw,0,n},key,0); return true;
}
// Room to stand near an item, on the floor it lies over.
debug_beside :: (x:float,y:float,z:float,wanted:bool)->bool,float64,float64,float64 {
    if !wanted || !net_patch return false,0,0,0;
    walk_visit(net_patch,x,z,y);
    for r:1..4 for k:0..11 {
        a:=x+0.45*cast(float)r*car_sin(0.5235988*cast(float)k); b:=z+0.45*cast(float)r*car_cos(0.5235988*cast(float)k); h:=cast(float)walk_height(a,b,y+0.3,WALK_NONE);
        if h<y-1.6 || h>y+0.35 || walk_blocked(a,h,b,1.74).solid || covered(.[a,h+1.5,b],.[x-a,y+0.15-h-1.5,z-b]) continue;
        q:Walker; q.x=a; q.z=b; q.ground=h; if walk_clear(*q,1.8) return true,a,h,b;
    }
    return false,0,0,0;
}
debug_item :: (key:u32)->bool { return key && key<60 && (key<43 || key>48) && key!=53 && key!=54 && key!=SUPPLY_ITEM; }
debug_near :: (p:*Walker,x:float64,z:float64)->bool { dx:=x-p.x; dz:=z-p.z; return dx*dx+dz*dz<100; }
debug_finish :: (slot:int,k:u32)->bool {
    return slot && !k;
}
// A finish for an item on the ground. The map's own loot carries none, so
// it becomes a dropped item in the same place. A new number tells everyone.
debug_dress :: (p:*Walker,c:Loot_Command)->bool {
    if c.take>=200000 {
        if c.take>=440000 || !net_match.elimination || !field_loaded return false;
        i:=cast(int)field_index[c.take-200000]-1; if i<0 || !field_available(i) || field_items[i]!=c.item return false;
        b:=field_drops[i]; if !debug_near(p,b.x,b.z) return false; if !c.quantity return true;
        slot:=loot_free(); if slot<0 return false; field_take(i); loot_publish(slot,b,c.item,1000*c.quantity); return true;
    }
    for *b:net_drops if b.id==c.take {
        if net_drop_items[it_index]!=c.item || !debug_near(p,b.x,b.z) return false;
        loot_publish(it_index,b.*,c.item,net_drop_condition[it_index]%1000+1000*c.quantity); return true;
    }
    return false;
}
debug_command :: (peer:*Net_Peer,id:u32,c:Loot_Command) {
    f:=*peer.fighter; p:=*peer.player; what:=cast(Debug_Command)c.entry; ok:=debug_allowed(peer,what);
    apart:=f.hp>0 && !vehicle_seated(id) && !round_flying(id);
    walk_body_count=0; sn:=car_sin(p.yaw); cs:=car_cos(p.yaw);
    if ok if what=={
        case .NOCLIP; ok=apart;
            if ok { f.fly=!f.fly; p.prone=false; p.flat=0; p.crouch=0; p.toggled=false; p.roll=0; p.stance_timer=0; p.stance_hold=0;
                if !f.fly { y:=net_floor(p.x,p.z,p.ground); low:=walk_ground(p.x,p.z,y); if y<low y=low; p.ground=y; p.y=0; p.vy=0; } }
        case .GOD; ok=f.hp>0; if ok { f.god=!f.god; if f.god { f.hp=100; f.bleed=0; f.fire_ticks=0; for *h:f.hurt h.*=.{}; } } // keeps running until it is turned off or the life ends
        case .TRAVEL; // tenths of a metre. drop is a height above -1000 m, and 0 lands from above
            x:=cast(float)cast,no_check(s32)c.item/10; z:=cast(float)cast,no_check(s32)c.quantity/10;
            ok=apart && x>-8000 && x<8200 && z>-8400 && z<7900;
            if ok { there,a,y,b:=debug_beside(x,cast(float)cast,no_check(s32)c.drop/10-1000,z,c.drop!=0); if !there there,a,y,b=round_place(x,z); if !there { a=x; b=z; y=round_terrain(x,z); }
                p.x=cast(float)a; p.z=cast(float)b; p.ground=cast(float)y; p.y=0; p.vy=0; p.dx_error=0; p.dz_error=0; }
        case .ITEM;
            n:=c.quantity; if !n n=1; if n>999 n=999; ok=apart && debug_item(c.item);
            if ok { spot:=loot_spot(p,n); if !spot.id { spot.x=p.x; spot.y=p.ground; spot.z=p.z; } ok=debug_place(c.item,n,spot.x,spot.z,spot.y+0.2,p.yaw); }
        case .ITEMS; ok=apart; n:=0; // one of everything, in rows ahead
            if ok for key:1..59 if debug_item(cast(u32)key) {
                u:=0.7*cast(float)(n%10)-3.15; v:=1.5+0.7*cast(float)(n/10); n+=1; many:u32=1; if (key>=6 && key<=10) || (key>=46 && key<=48) many=30;
                if !debug_place(cast(u32)key,many,p.x-v*sn+u*cs,p.z-v*cs-u*sn,p.ground+0.5,p.yaw) { ok=false; break; }
            }
        case .CAR; ok=apart && c.item>=1 && c.item<=4;
            if ok { row:=0; for k:1..CAR_LOOSE { v:=*net_vehicles[k]; if !v.kind { row=k; break; } used:=false; for v.occupants if it used=true; if !used && !row row=k; }
                ok=row!=0; if ok ok=debug_car(row,cast(int)c.item,p.x-6*sn,p.z-6*cs,p.ground+0.5,p.yaw+cast(float)1.5707963); }
        case .DUMMY; ok=apart && !(net_round.active && !training_on);
            if ok { ok=false; for *q:server_peers if !q.session {
                k:=it_index; if !player_seat(q,-1) break; debug_dummy_session[k]=q.session;
                debug_dummy[k]=id; q.fighter.hp=100; q.player=p.*; q.player.x=p.x-4*sn; q.player.z=p.z-4*cs; q.player.yaw=p.yaw+cast(float)3.1415927; q.fighter.fly=false; q.fighter.god=false; q.fighter.holstered=true;
                net_patch=server_patch(k); q.player.ground=net_floor(q.player.x,q.player.z,p.ground+0.5); q.player.y=0; net_round_players[k].chute=0;
                q.fighter.vest=0; q.fighter.helmet=0; if c.item>=2 { q.fighter.vest=ifx c.item==2 then 25.0 else 50.0; q.fighter.stash.vest_kind=ifx c.item==2 then cast(u32)1 else 2; } if c.item>=4 { q.fighter.helmet=1; q.fighter.stash.head=11; } if c.quantity free_armor(*q.fighter,(c.quantity>>1)&3,(c.quantity>>3)&3); // the page names both
                copy_string(net_names[k],"Dummy"); ok=true; break;
            } }
        case .GIVE; ok=free_on && f.hp>0; if ok ok=free_give(f,c.item,c.quantity);
        case .BOT; ok=free_on && apart; if ok ok=free_crowd(id,c.item,c.quantity);
        case .CLEAR; ok=free_on; if ok free_clear(c.item);
        case .PLAYERS; debug_seen[id-1]=ifx c.item then peer.session else 0;
        case .HIT; ok=f.hp>0 && c.item<=2; if ok fighter_hit(f,GUN_AR,cast(int)c.item,0);
        case .RESPAWN; ok=!net_round.active || training_on;
            if ok { fleet_leave(id); life:=f.life+1; kills:=f.kills; deaths:=f.deaths; seed:=f.seed; inventory_spawn(f); f.seed=seed; f.life=life; f.kills=kills; f.deaths=deaths;
                if training_on training_deploy(peer,id); else peer.player=net_spawn(cast(int)id-1); }
        case .SKIN; // quantity is the finish, 0 for none. take names an item on the ground, drop a car's row, neither the weapon in hand
            if c.drop {
                ok=c.drop<cast(u32)net_vehicles.count; if ok { v:=*net_vehicles[c.drop]; ok=v.kind>CAR_CRUISER && cast(u32)v.kind==c.item && debug_near(p,v.x,v.z) && debug_finish(8+cast(int)v.kind,c.quantity);
                    if ok v.paint=ifx c.quantity then cast(u8)(c.quantity-1) else 0; }
            } else if c.take ok=apart && c.item<60 && debug_finish(cast(int)item_looks[c.item],c.quantity) && debug_dress(p,c);
            else { cell,item:=debug_held(f); ok=cell!=0 && item==c.item && debug_finish(cast(int)item_looks[item],c.quantity); if ok f.cell_look[cell-1]=1000*c.quantity; }
        case; ok=false;
    }
    if !ok inventory_note(f,.UNAVAILABLE);
    net_patch=server_patch(cast(int)id-1); vehicle_select(id);
}
debug_car :: (row:int,kind:int,x:float,z:float,level:float,yaw:float)->bool {
    kept:=net_vehicles[row]; v:=*net_vehicles[row]; v.*=.{}; fleet_index(); v.id=cast(u16)row; vehicle_init(v,kind);
    walk_visit(net_patch,x,z,level); ok:=vehicle_place(v,x,z,level,yaw); if ok { hit:=fleet_overlaps(row,kind,v.x,v.y,v.z,v.angle); ok=!hit; }
    if !ok v.*=kept; else { cargo_select(row); cargo_reset(); car_upended[row]=0; car_contacts[row]=.{}; car_moment_count[row]=0; }
    fleet_index(); vehicle_rides(); return ok;
}
// Dummies stand until they have been dead for two seconds or their owner is gone.
debug_tick :: () {
    for *who:debug_dummy if who.* {
        q:=*server_peers[it_index]; if q.session!=debug_dummy_session[it_index] { who.*=0; continue; }
        if !server_peers[who.*-1].session || q.fighter.dead_ticks>120 { who.*=0; leave_game(q); continue; }
    }
}
