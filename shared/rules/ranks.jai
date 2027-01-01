// The ranks, the same in Solo, Duos and Threes. January had them in Solo only. The game, the account service and the website share this.
// Thresholds of Preseason 3, on the summed score of ten matches.
RANK_NAMES :: string.["","BRONZE","SILVER","GOLD","PLATINUM","DIAMOND","ROYALTY"];
RANK_SCORES :: int.[1,450000,700000,1125000,1500000,2065000];
RANK_ROUNDS :: 10;
round_tier :: (count:int,total:int)->u32 {
    if count<RANK_ROUNDS return 0; tier:u32; for RANK_SCORES if total>=it tier=cast(u32)it_index+1; return tier;
}
// 1 is the highest and 5 the lowest. It depends on the others in the tier: how
// many of its "players" have a "better" score. January's top 2 percent were
// division 1. The other three limits are our estimate.
rank_division :: (better:int,players:int)->int {
    if better*100<players*2 return 1; for int.[25,50,75] if better*100<players*it return it_index+2; return 5;
}
