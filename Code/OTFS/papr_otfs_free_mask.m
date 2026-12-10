function free = papr_otfs_free_mask(map, loopLen)
%PAPR_OTFS_FREE_MASK Samples of an OTFS loop that PAPR_CP_SHAPE may change.
%   FREE = PAPR_OTFS_FREE_MASK(MAP, LOOPLEN) marks the first half of every
%   frame's cyclic prefix in a LOOPLEN-sample loop whose burst is the frames
%   in MAP (PAPR_OTFS_MAP) from sample 1, plus, when the loop has padding,
%   half the shortest frame CP after the burst (the fade-out PAPR_OTFS_CROSSFADE
%   writes there).
%
%   It is the OTFS counterpart of PAPR_5G_FREE_MASK with the frame in place
%   of the OFDM symbol: the frame, not the symbol, is what the cyclic prefix
%   makes cyclic, and the frame body has no hard edges inside it (see
%   PAPR_OTFS_FRAMES), so the frame boundaries are the only transitions the
%   transmit filter's ringing has to be moved away from. A frame CP is the N
%   NR CPs added up, so its free half is far longer than any filter's ringing
%   and longer than one NR CP, which is the delay spread the guard assumes.
%
%   See also PAPR_OTFS_CROSSFADE, PAPR_CP_SHAPE, PAPR_5G_FREE_MASK.

free = false(loopLen, 1);
for f = 1:numel(map.start)
    free(map.start(f) + (1:floor(map.cpLen(f)/2))) = true;
end
if loopLen > map.total
    n = min(floor(min(map.cpLen)/2), loopLen - map.total);
    free(map.total + (1:n)) = true;
end
end
