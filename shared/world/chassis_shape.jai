// The triangles of the cars, for bullets. .pack/bake_cars.py makes them out of the models.
Chassis_Face :: struct { a,b,c:V3; }
chassis_faces:[131072]Chassis_Face;
chassis_bounds:[4096]Cover_Box; // of each 32
chassis_count:int;
chassis_first:[6]int; // face ranges by kind, padded to whole blocks
chassis_open :: ()->bool {
    if chassis_count return true;
    file:=find_file("cars"); first:[6]s32;
    if !file || !read_file(file,first.data,24) || first[5]>chassis_faces.count || !read_file(file,chassis_faces.data,first[5]*size_of(Chassis_Face),24) { print("cars.bin is missing\n"); return false; }
    for first chassis_first[it_index]=it;
    chassis_count=first[5];
    for i:0..chassis_count-1 {
        f:=*chassis_faces[i]; box:=*chassis_bounds[i/32];
        if i%32==0 { box.lo=f.a; box.hi=f.a; }
        for h:0..2 { box.lo[h]=min(box.lo[h],min(f.a[h],min(f.b[h],f.c[h]))); box.hi[h]=max(box.hi[h],max(f.a[h],max(f.b[h],f.c[h]))); }
    }
    return true;
}
chassis_local :: (c:*Vehicle_Frame,p:V3)->V3 {
    x:=p[0]-c.x; h:=p[1]-c.y; z:=p[2]-c.z;
    u:=x*car_cos(c.angle)-z*car_sin(c.angle);
    v:=x*car_sin(c.angle)+z*car_cos(c.angle);
    k:=h*car_cos(c.pitch)-v*car_sin(c.pitch);
    return .[u*car_cos(c.roll)+k*car_sin(c.roll),k*car_cos(c.roll)-u*car_sin(c.roll),v*car_cos(c.pitch)+h*car_sin(c.pitch)];
}
chassis_ray :: (c:*Vehicle_Frame,start:V3,delta:V3,hit:**Chassis_Face=null,after:*Vehicle_Frame=null)->float {
    if !chassis_count return 1;
    end:=c; if after end=after; // where the car is when the segment ends
    a:=chassis_local(c,start); b:=chassis_local(end,.[start[0]+delta[0],start[1]+delta[1],start[2]+delta[2]]);
    d:V3=.[b[0]-a[0],b[1]-a[1],b[2]-a[2]];
    span:Cover_Box;
    for j:0..2 { span.lo[j]=car_min(a[j],b[j]); span.hi[j]=car_max(a[j],b[j]); }
    best:float=1; face:*Chassis_Face;
    for i:chassis_first[c.kind]/32..chassis_first[c.kind+1]/32-1 {
        box:=*chassis_bounds[i];
        if !cover_overlap(*span,box.lo,box.hi) continue;
        for j:32*i..32*i+31 {
            f:=*chassis_faces[j];
            t:=cover_fraction(a,d,f.a,f.b,f.c);
            if t==1 t=cover_fraction(a,d,f.a,f.c,f.b);
            if t<best { best=t; face=f; }
        }
    }
    if hit hit.*=face;
    return best;
}
