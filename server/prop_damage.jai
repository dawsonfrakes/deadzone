// Persistent damage is authoritative. Only the transition to destroyed
// becomes a network event, as with game/breakables.lua X notifications.
prop_damage:[PLACEMENT_LIMIT]float;
prop_hit :: (key:u32,amount:float,point:V3,cause:u32) {
    if key>=PLACEMENT_LIMIT { fuel_hit(key-PLACEMENT_LIMIT,amount); return; }
    if net_breaks[key] || amount<=0 return;
    kind:=cover_table.kind[key];
    if !kind || kind==2 return;
    prop_damage[key]+=amount;
    if prop_damage[key]<100 && !(kind==1 && cover_table.porous[key]) return;
    e:Break_Event;
    e.key=key;
    e.cause=cause; e.x=point[0]; e.y=point[1]; e.z=point[2];
    if kind==1 {
        obj:=fixed_props[fixed_lookup[key]-1];
        if obj.barrel {
            e.explosive=true;
            e.x=obj.pos[0]; e.y=obj.pos[1]+0.5; e.z=obj.pos[2];
        }
    }
    if !net_break_append(e) assert(false,"Invalid projectile contact");
}
// game/ordnance.lua. A can of biofuel on the ground is a prop of its own:
// rounds stop at it, and it goes up after as much damage as a barrel.
FUEL_ITEM :: 20; FUEL_MIDDLE :: 0.187;
FUEL_HALF :: float.[0.099,0.187,0.20];
fuel_hurt:[NET_DROPS]float; fuel_of:[NET_DROPS]u32;
fuel_due:[NET_DROPS]V3; fuel_due_count:int; // cans waiting to go up
fuel_hit :: (slot:int,amount:float) {
    b:=*net_drops[slot]; if !b.id || net_drop_items[slot]!=FUEL_ITEM return;
    if fuel_of[slot]!=b.id { fuel_of[slot]=b.id; fuel_hurt[slot]=0; }
    fuel_hurt[slot]+=amount; if fuel_hurt[slot]<100 return;
    fuel_due[fuel_due_count]=.[b.x,b.y+FUEL_MIDDLE,b.z]; fuel_due_count+=1;
    b.*=.{}; net_drop_items[slot]=0; net_drop_condition[slot]=0;
}
fuel_contact :: (o:V3,d:V3)->float,int {
    limit:float=1; found:= -1;
    for b:net_drops if b.id && net_drop_items[it_index]==FUEL_ITEM {
        from:=prop_sub(o,.[b.x,b.y+FUEL_MIDDLE,b.z]); near:float= -1; far:=limit; hit:=true;
        for r,k:FUEL_HALF {
            if walk_abs(d[k])<0.00000001 { if walk_abs(from[k])>r { hit=false; break; } continue; }
            u:=(-r-from[k])/d[k]; v:=(r-from[k])/d[k]; if u>v { w:=u; u=v; v=w; }
            if u>near near=u; if v<far far=v;
        }
        if hit && near>0 && near<=far { limit=near; found=it_index; }
    }
    return limit,found;
}
prop_edge :: (a:V3,d:V3)->float {
    dd:=prop_dot(d,d);
    if dd==0 return prop_dot(a,a);
    p:=prop_add(a,d,car_range(-prop_dot(a,d)/dd,0,1));
    return prop_dot(p,p);
}
// game/staticworld.lua faceDistance2. Project onto the triangle when
// possible and use the closest edge for outside and degenerate cases.
prop_distance2 :: (p:V3,a:V3,b:V3,c:V3)->float {
    r:=prop_sub(a,p); u:=prop_sub(b,a); v:=prop_sub(c,a);
    uu:=prop_dot(u,u); uv:=prop_dot(u,v); vv:=prop_dot(v,v);
    au:=prop_dot(r,u); av:=prop_dot(r,v);
    det:=uu*vv-uv*uv; s:=uv*av-vv*au; t:=uv*au-uu*av;
    if det>0 && s>=0 && t>=0 && s+t<=det {
        d:=prop_add(prop_add(r,u,s/det),v,t/det);
        return prop_dot(d,d);
    }
    return car_min(prop_edge(r,u),car_min(prop_edge(r,v),prop_edge(prop_sub(b,p),prop_sub(c,b))));
}
Prop_Scan :: struct {
    origin,delta:V3;
    blast,thrown:bool;
    limit:float=1;
    owner:u32;
    normal:V3;
}
// One sparse entry per owner, shared by every panel of that placement.
// Negative values are never distances. Store a presence bit separately to
// avoid cancellation at t near zero and clear only the touched entries.
prop_seen:[PLACEMENT_LIMIT]bool;
prop_nearest:[PLACEMENT_LIMIT]float;
prop_keys:[PLACEMENT_LIMIT]u32;
prop_count:int;
prop_clear :: () {
    for i:0..prop_count-1 prop_seen[prop_keys[i]]=false;
    prop_count=0;
}
prop_face :: (q:*Prop_Scan,owner:u32,a:V3,b:V3,c:V3,sheet:bool) {
    kind:u8; key:u32;
    if owner {
        key=owner-1; kind=cover_table.kind[key];
        if kind==2 || net_breaks[key] return;
    }
    t:float;
    if q.blast {
        if kind<3 || kind>6 return;
        t=prop_distance2(q.origin,a,b,c);
        if t>25 return;
    } else {
        t=cover_fraction(q.origin,q.delta,a,b,c);
        if t>=1 && (kind==3 || sheet) t=cover_fraction(q.origin,q.delta,a,c,b);
        if t>=1 || t>q.limit return;
        if !owner || q.thrown || !cover_table.porous[key] {
            if t<q.limit {
                q.limit=t; q.owner=owner;
                u:=prop_sub(b,a); v:=prop_sub(c,a);
                q.normal=.[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]];
            }
            return;
        }
        if !kind return;
    }
    if !prop_seen[key] {
        prop_keys[prop_count]=key; prop_count+=1;
        prop_seen[key]=true; prop_nearest[key]=t;
    } else if t<prop_nearest[key] prop_nearest[key]=t;
}
prop_scan :: (q:*Prop_Scan) {
    if !q.blast {
        t,n:=solid_fraction(q.origin,q.delta);
        if t<q.limit { q.limit=t; q.owner=0; q.normal=n; }
    }
    if q.blast {
        reach:V3=.[5,5,5]; land_box(prop_sub(q.origin,reach),prop_add(q.origin,reach,1));
        for i:0..land_list_count-1 { f:=*land_faces[land_list[i]]; if f.owner prop_face(q,f.owner,f.a,f.b,f.c,false); }
        return;
    }
    w:=land_line(q.origin,q.delta);
    while land_next(*w,q.limit) for i:0..land_list_count-1 { f:=*land_faces[land_list[i]]; prop_face(q,f.owner,f.a,f.b,f.c,false); }
}
// town.sweep. Glass breaks and passes the round. A closed door, or the metal
// frame of a glass door, stops it.
prop_panels :: (origin:V3,delta:V3,limit:float,thrown:bool)->float,int {
    at:float; index:= -1;
    for 1..16 {
        left:=1-at;
        panel,t,a,b:=solid_panel_hit(prop_add(origin,delta,at),.[delta[0]*left,delta[1]*left,delta[2]*left],1);
        t=at+t*left;
        if panel<0 || t>=limit return limit,index;
        p:=*solid_panels[panel];
        if thrown || net_breaks[p.key] || !panel_glass(p,a,b) return t,panel;
        e:Break_Event; point:=prop_add(origin,delta,t);
        e.key=p.key;
        e.cause=1; e.x=point[0]; e.y=point[1]; e.z=point[2];
        if !net_break_append(e) assert(false,"Invalid pane contact");
        at=t+0.0001/car_max(0.0001,cast(float)sqrt_fn(prop_dot(delta,delta)));
        if at>=limit return limit,index;
    }
    return limit,index;
}
prop_blast :: (pos:V3,power:float,kind:u32=1,mark:u32=0,by:Blame=.{}) {
    first:=net_break_count; blast_by=by;
    prop_blast_once(pos,power,kind,mark);
    prop_detonate(first); blast_by=.{};
}
// Glass within the same five meters as the props. A pane ends the blast's
// ray no more than a wire fence does, so nothing is checked in between.
prop_blast_panes :: (pos:V3) {
    // A pane can be stored up to 8 m from the end that is closest.
    reach:float=13;
    for tz:grid(pos[2]+246-reach,64)..grid(pos[2]+246+reach,64) for tx:grid(pos[0]-112-reach,64)..grid(pos[0]-112+reach,64) {
        if tx< -128 || tx>127 || tz< -128 || tz>127 continue;
        tile:=(tz+128)*256+tx+128;
        for i:cast(int)solid_panel_first[tile]..cast(int)solid_panel_first[tile+1]-1 {
            p:=*solid_panels[i];
            if !p.glass || net_breaks[p.key] continue;
            d:=prop_sub(pos,p.base);
            if walk_abs(d[0])>reach || walk_abs(d[2])>reach continue;
            u,v:=panel_axes(i);
            a:=car_max(0,car_min(p.width,prop_dot(d,u))); b:=car_max(0,car_min(p.height,prop_dot(d,v)));
            near:=prop_add(prop_add(p.base,u,a),v,b); d=prop_sub(pos,near);
            if prop_dot(d,d)>25 continue;
            e:Break_Event; e.key=p.key;
            e.cause=2; e.x=near[0]; e.y=near[1]; e.z=near[2];
            if !net_break_append(e) assert(false,"Invalid pane in a blast");
        }
    }
}
prop_blast_once :: (pos:V3,power:float,kind:u32,mark:u32=0) {
    surface:=mark; // the ground under a grenade, or chassis_mark
    if kind==1 surface=blast_surface(pos);
    net_explosions[net_explosion_count%64]=.{pos[0],pos[1],pos[2],power,kind,server_clock,surface};
    net_explosion_count+=1;
    for *peer:server_peers {
        if !peer.session || peer.fighter.hp<=0 || peer.fighter.god || fort_peace() continue;
        p:=*peer.player;
        d:=prop_sub(.[p.x,p.ground+p.y,p.z],pos);
        if walk_abs(d[0])>5 || walk_abs(d[2])>5 || walk_abs(d[1])>3 continue;
        loss:=cast(int)(100*power/car_max(1,cast(float)sqrt_fn(prop_dot(d,d))));
        was:=peer.fighter.hp; peer.fighter.hp=car_max(0,was-cast(float)loss/100);
        hurt_from(*peer.fighter,-d[0],-d[2],cast(float)loss/100);
        if blast_by.cause {
            id:=cast(u32)it_index+1; owner:=blast_by.owner; if owner && server_peers[owner-1].session!=blast_by.session owner=0;
            round_harm(id,owner,was-peer.fighter.hp); if peer.fighter.hp<=0 round_credit(id,owner,blast_by.cause);
        }
    }
    for i:0..fleet_count-1 {
        car:=*net_vehicles[fleet_ids[i]]; if car.damage>=100000 continue;
        d:=prop_sub(pos,.[car.x,car.y,car.z]);
        d2:=prop_dot(d,d);
        if d2<=25 && chassis_hit(car,cast(u32)(1000*power/car_max(1,cast(float)sqrt_fn(d2))))
            prop_blast_once(.[car.x,car.y,car.z],100,2,chassis_mark(car));
    }
    q:Prop_Scan; q.origin=pos; q.blast=true;
    prop_scan(*q);
    for i:0..prop_count-1 {
        key:=prop_keys[i];
        prop_hit(key,power/car_max(1,cast(float)sqrt_fn(prop_nearest[key])),pos,2);
    }
    prop_clear();
    prop_blast_panes(pos);
    for i:0..fixed_count-1 {
        obj:=*fixed_props[i];
        if net_breaks[obj.key] continue;
        d:=prop_sub(pos,obj.pos); d[1]-=0.5;
        if walk_abs(d[0])>=5 || walk_abs(d[2])>=5 continue;
        d2:=prop_dot(d,d);
        if d2<=25 prop_hit(obj.key,power/car_max(1,cast(float)sqrt_fn(d2)),obj.pos,2);
    }
    for b:net_drops if b.id && net_drop_items[it_index]==FUEL_ITEM {
        d:=prop_sub(pos,.[b.x,b.y+FUEL_MIDDLE,b.z]); d2:=prop_dot(d,d);
        if d2<=25 fuel_hit(it_index,power/car_max(1,cast(float)sqrt_fn(d2)));
    }
}
// Destruction is committed before the blast. Use the append-only event
// journal itself as a bounded work queue, including chained detonations.
prop_detonate :: (first:u32) {
    index:=first;
    while true {
        if index<net_break_count {
            e:=net_break_events[index]; index+=1;
            if e.explosive prop_blast_once(.[e.x,e.y,e.z],100,3);
        } else if fuel_due_count {
            fuel_due_count-=1; at:=fuel_due[fuel_due_count]; // a copy: the blast may queue another can here
            prop_blast_once(at,100,4);
        }
        else break;
    }
}
Prop_Hit :: struct { key:u32; point:V3; amount:float; }
prop_hits:[12*65]Prop_Hit;
prop_hits_count:int;
prop_queue :: (q:*Prop_Scan,r:*Flying_Round,key:u32,t:float) {
    for i:0..r.n_crossed-1 if r.crossed[i]==key return;
    if key<PLACEMENT_LIMIT && cover_table.porous[key] {
        if r.n_crossed>=r.crossed.count return;
        r.crossed[r.n_crossed]=key; r.n_crossed+=1;
    }
    amount:=gun_specs[r.weapon-1].body; if r.arrow amount=ARROW_BODY[r.arrow-1];
    if r.weapon==GUN_SG {
        distance:=r.distance+t*cast(float)sqrt_fn(prop_dot(q.delta,q.delta));
        amount-=amount*0.9*car_range((distance-5)/15,0,1);
    }
    for i:0..prop_hits_count-1 if prop_hits[i].key==key {
        prop_hits[i].amount+=amount;
        return;
    }
    hit:=*prop_hits[prop_hits_count]; prop_hits_count+=1;
    hit.key=key; hit.amount=amount; hit.point=prop_add(q.origin,q.delta,t);
}
prop_trace :: (r:*Flying_Round,travel:V3)->bool {
    delta:=travel; seen:=true; far_owner:u32; far_body,far_door:bool;
    q:Prop_Scan; q.origin=.[r.x,r.y,r.z];
    if r.ticks==1 {
        // town.sweep. The camera must see the contact and the hands must
        // reach it, so a round cannot leave through the wall beside the player.
        end:=prop_add(q.origin,travel,1);
        q.origin=r.cam; q.delta=prop_sub(end,r.cam);
        prop_scan(*q);
        body:=chassis_contact(q.origin,q.delta); if body<q.limit q.limit=body;
        can:=fuel_contact(q.origin,q.delta); if can<q.limit { q.limit=can; body=can; }
        leaf,panel:=prop_panels(q.origin,q.delta,q.limit,false); if panel>=0 q.limit=leaf;
        prop_clear();
        if q.limit<1 {
            // Reach just past the face so the second trace meets it as well.
            seen=false; far_owner=q.owner; far_door=panel>=0; far_body=!far_door && body==q.limit;
            if far_door || far_body far_owner=0;
            reach:=0.02/car_max(0.0001,cast(float)sqrt_fn(prop_dot(q.delta,q.delta)));
            end=prop_add(r.cam,q.delta,q.limit+reach);
        }
        fresh:Prop_Scan; q=fresh;
        q.origin=r.hand; delta=prop_sub(end,r.hand);
    }
    q.delta=delta;
    prop_scan(*q);
    body,car:=chassis_contact(q.origin,delta);
    if body<q.limit { q.limit=body; q.owner=0; }
    leaf,panel:=prop_panels(q.origin,delta,q.limit,false);
    if panel>=0 { q.limit=leaf; q.owner=0; }
    can,fuel:=fuel_contact(q.origin,delta);
    if fuel>=0 && can<q.limit { q.limit=can; q.owner=0; prop_queue(*q,r,cast(u32)(PLACEMENT_LIMIT+fuel),can); }
    else fuel= -1;
    if q.owner && cover_table.kind[q.owner-1] prop_queue(*q,r,q.owner-1,q.limit);
    for i:0..prop_count-1 {
        key:=prop_keys[i];
        if prop_nearest[key]<=q.limit prop_queue(*q,r,key,prop_nearest[key]);
    }
    prop_clear();
    if body<1 && body==q.limit && !q.owner chassis_shot(car,r.weapon,r.distance+body*cast(float)sqrt_fn(prop_dot(delta,delta)),blame_shot(r));
    if q.limit<1 {
        at:=prop_add(q.origin,delta,q.limit);
        if fuel>=0 { dir:=frag_unit(delta); bullet_add(r,at,.[-dir[0],-dir[1],-dir[2]],5,false); if bullet_note_count bullet_notes[bullet_note_count-1].flags|=16; }
        else bullet_contact(r,q.origin,at,q.owner,panel<0 && body==q.limit,panel>=0);
        r.x=at[0]; r.y=at[1]; r.z=at[2];
    } else if !seen bullet_contact(r,r.cam,prop_add(q.origin,delta,1),far_owner,far_body,far_door);
    return q.limit<1 || !seen;
}
// Resolve all pellets in a shell against the same cover for this tick.
prop_commit :: (by:*Flying_Round=null) {
    first:=net_break_count;
    for i:0..prop_hits_count-1 {
        hit:=*prop_hits[i]; prop_hit(hit.key,hit.amount,hit.point,1);
    }
    prop_hits_count=0;
    blast_by=blame_shot(by); prop_detonate(first); blast_by=.{};
}
