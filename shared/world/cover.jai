//
// Lines of sight and flight
//

// Where a line goes through the front of a triangle, as a part of its length. 1 if it does not.
cover_fraction :: (start:V3,delta:V3,a:V3,b:V3,c:V3)->float {
    bx:=b[0]-a[0]; by:=b[1]-a[1]; bz:=b[2]-a[2];
    cx:=c[0]-a[0]; cy:=c[1]-a[1]; cz:=c[2]-a[2];
    px:=delta[1]*cz-delta[2]*cy;
    py:=delta[2]*cx-delta[0]*cz;
    pz:=delta[0]*cy-delta[1]*cx;
    det:=bx*px+by*py+bz*pz;
    if det<=0.000000000001 return 1;
    sx:=start[0]-a[0]; sy:=start[1]-a[1]; sz:=start[2]-a[2];
    u:=sx*px+sy*py+sz*pz;
    if u<0 || u>det return 1;
    qx:=sy*bz-sz*by; qy:=sz*bx-sx*bz; qz:=sx*by-sy*bx;
    v:=delta[0]*qx+delta[1]*qy+delta[2]*qz;
    if v<0 || u+v>det return 1;
    t:=cx*qx+cy*qy+cz*qz;
    if t<0 || t>=det return 1;
    return t/det;
}
Cover_Box :: struct { lo,hi:V3; }
cover_overlap :: (a:*Cover_Box,lo:V3,hi:V3)->bool {
    for k:0..2 if a.lo[k]>hi[k] || a.hi[k]<lo[k] return false;
    return true;
}
// The first wall, trunk or ground on a line, whose it is and which way it looks
cover_ray :: (from:V3,d:V3,limit:float=1,two_sided:bool=false)->float,u32,V3 {
    best:=limit; owner:u32; normal:V3; found:*Walk_Face; back:bool;
    w:=land_line(from,d);
    while land_next(*w,best) for i:0..land_list_count-1 {
        f:=*land_faces[land_list[i]];
        t:=cover_fraction(from,d,f.a,f.b,f.c); behind:=false;
        if t>=1 && two_sided { t=cover_fraction(from,d,f.a,f.c,f.b); behind=true; }
        if t<best && walk_solid(f) { best=t; found=f; back=behind; }
    }
    if found {
        owner=found.owner; u:=prop_sub(found.b,found.a); v:=prop_sub(found.c,found.a);
        normal=frag_unit(.[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]]);
        if back normal=.[-normal[0],-normal[1],-normal[2]];
    }
    t,n:=tree_ray(from,d,best); if t<best { best=t; owner=0; normal=n; }
    t,n=land_ray(from,d,best);  if t<best { best=t; owner=0; normal=n; }
    return best,owner,normal;
}
// Whether anything stands between two places
covered :: (a:V3,d:V3)->bool {
    w:=land_line(a,d);
    while land_next(*w,1) for i:0..land_list_count-1 {
        f:=*land_faces[land_list[i]]; if f.owner && (cover_table.porous[f.owner-1] || net_breaks[f.owner-1]) continue;
        if cover_fraction(a,d,f.a,f.b,f.c)<1 return true;
    }
    t:=tree_ray(a,d,1); if t<1 return true;
    t=land_ray(a,d,1); return t<1;
}

// What a blast does there: 0 in the air, 1 earth, 2 metal, 3 water, 4 hard ground
blast_surface :: (pos:V3)->u32 {
    ground:=walk_ground(pos[0],pos[2],-10000); support:=ground; id:=land_surface(pos[0],pos[2]);
    top:=pos[1]+0.32;
    hit:=cover_down(.[pos[0],top,pos[2]],0.64); if hit>support support=hit;
    if walk_abs(support-pos[1])>=0.32 return 0;
    if support-ground>=0.35 return 4;
    if id==2 || id==3 return 1;
    if id>=5 && id<=7 return 2;
    if id==10 || id==11 return 3;
    return 4;
}
cover_down :: (from:V3,drop:float)->float {
    d:V3=.[0,-drop,0]; w:=land_line(from,d); best:float=1;
    while land_next(*w,best) for i:0..land_list_count-1 { f:=*land_faces[land_list[i]]; t:=cover_fraction(from,d,f.a,f.b,f.c); if t<best && walk_solid(f) best=t; }
    return ifx best<1 then from[1]-drop*best else cast(float)-10000;
}
