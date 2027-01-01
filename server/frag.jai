// Shared presentation clocks live on Fighter. Only the authority spawns,
// sweeps, bounces and detonates live M67s.
FRAG_GRAVITY :: 17.34;
frag_trace :: (p:V3,d:V3,airborne:bool=false)->float,V3 {
    q:Prop_Scan; q.origin=p; q.delta=d; q.thrown=true;
    prop_scan(*q); prop_clear();
    t:=q.limit; normal:=q.normal;
    leaf,panel:=prop_panels(p,d,t,true);
    if panel>=0 {
        t=leaf; u,v,n:=panel_axes(panel); s:=*solid_panels[panel];
        if !s.roof && !s.tilted n=.[u[2],0,-u[0]];
        if prop_dot(n,d)>0 n=.[-n[0],-n[1],-n[2]];
        normal=n;
    }
    if airborne {
        n:V3; body:=chassis_contact(p,d,*n);
        if body<t { t=body; normal=n; }
    }
    // Refine the first crossing of the ground. The actual
    // flight chord is under a metre. The chase aim ray can be much longer.
    steps:=cast(int)(car_max(walk_abs(d[0]),walk_abs(d[2]))*t)+1;
    for i:1..steps {
        f:=t*cast(float)i/cast(float)steps;
        pt:=prop_add(p,d,f);
        h:=walk_ground(pt[0],pt[2],-10000);
        if pt[1]>h continue;
        lo:=f-t/cast(float)steps; hi:=f;
        for 1..9 {
            mid:=(lo+hi)*0.5; b:=prop_add(p,d,mid);
            if b[1]<=walk_ground(b[0],b[2],-10000) hi=mid; else lo=mid;
        }
        end:=prop_add(p,d,hi); t=hi;
        x:=end[0]; z:=end[2];
        normal=.[walk_ground(x-0.05,z,h)-walk_ground(x+0.05,z,h),0.1,walk_ground(x,z-0.05,h)-walk_ground(x,z+0.05,h)];
        break;
    }
    return t,frag_unit(normal);
}
frag_landed:[64]bool;
frag_serial:u32;
frag_release :: (id:u32,p:*Walker,kind:u32=0) {
    if net_frag_count>=net_fragments.count return;
    sn:=car_sin(p.yaw); cs:=car_cos(p.yaw);
    dir:=walk_look(p);
    hand:V3=.[p.x,p.ground+p.y+1.5-0.56*p.crouch-1.2*p.flat,p.z];
    x,y,z:=walk_camera(p); cam:V3=.[x,y,z];
    ray:=prop_add(.[0,0,0],dir,80);
    t:=frag_trace(cam,ray); target:=prop_add(cam,ray,t);
    offset:V3=.[cs*0.36-sn*0.13,0.375,-sn*0.36-cs*0.13];
    free:=frag_trace(hand,offset);
    if free>=1 hand=prop_add(hand,offset,1);
    aim:=prop_sub(target,hand);
    if prop_dot(aim,dir)>0.1 dir=frag_unit(aim);
    flat:=cast(float)sqrt_fn(dir[0]*dir[0]+dir[2]*dir[2]);
    if flat>0.001 {
        lifted:=flat*car_cos(0.14)-dir[1]*car_sin(0.14);
        if lifted<=0 dir=.[0,1,0];
        else dir=.[dir[0]*lifted/flat,dir[1]*car_cos(0.14)+flat*car_sin(0.14),dir[2]*lifted/flat];
    }
    frag_landed[net_frag_count]=false;
    net_fragments[net_frag_count]=.{hand[0],hand[1],hand[2],dir[0]*30,dir[1]*30,dir[2]*30,id,0,0,kind,0,0,frag_serial};
    frag_serial+=1; fire_floors[net_frag_count].known=false;
    net_frag_count+=1;
}
frag_rebound :: (v:V3,n:V3)->V3 {
    inward:= -prop_dot(v,n);
    tangent:=prop_add(v,n,inward);
    speed:=cast(float)sqrt_fn(prop_dot(tangent,tangent));
    result:V3;
    if n[1]<=0.6 || speed<=inward || inward<=0 {
        result=prop_add(.[0,0,0],prop_add(v,n,1.32*inward),0.54);
    } else {
        skim:=car_min(1,speed/inward-1);
        loss:=car_min(0.46,0.86*inward/speed);
        result=prop_add(prop_add(.[0,0,0],tangent,1-loss),n,(0.1728-0.1328*skim)*inward);
    }
    if n[1]>0.6 && prop_dot(result,result)<1.8*1.8 return .[0,0,0];
    return result;
}
frag_step :: () {
    keep:u32;
    for i:0..cast(int)net_frag_count-1 {
        a:=net_fragments[i]; a.age+=1;
        pos:V3=.[a.x,a.y,a.z]; broke:=false;
        if a.vx!=0 || a.vy!=0 || a.vz!=0 {
            a.spin+=1;
            delta:V3=.[a.vx/60,(a.vy-0.5*FRAG_GRAVITY/60)/60,a.vz/60];
            a.vy-=FRAG_GRAVITY/60;
            t,n:=frag_trace(pos,delta,true);
            pos=prop_add(pos,delta,t);
            if t<1 {
                a.last_contact=a.age;
                pos=prop_add(pos,n,0.05);
                if !frag_landed[i] {
                    if a.kind!=1 loot_emit(3,a.owner,pos[0],pos[1],pos[2]);
                    frag_landed[i]=true;
                }
                v:=frag_rebound(.[a.vx,a.vy,a.vz],n);
                if a.kind==1 { v=.[0,0,0]; broke=true; }
                a.vx=v[0]; a.vy=v[1]; a.vz=v[2];
            }
            a.x=pos[0]; a.y=pos[1]; a.z=pos[2];
        }
        if !a.phase && ((a.kind==1 && (broke || a.age>=600)) || (a.kind!=1 && a.age>=THROW_FUSE[a.kind])) {
            if !a.kind { frag_burst(pos,a.owner); continue; }
            a.phase=1; a.age=0; a.last_contact=0;
        }
        if a.phase {
            if a.kind==1 fire_expose(*fire_floors[i],*a);
            if a.kind==2 gas_breathe(*a);
            if a.age>=THROW_LIFE[a.kind] continue;
        }
        if keep!=cast(u32)i fire_floors[keep]=fire_floors[i];
        frag_landed[keep]=frag_landed[i]; net_fragments[keep]=a; keep+=1;
    }
    net_frag_count=keep;
}
