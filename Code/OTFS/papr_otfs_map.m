function map = papr_otfs_map(info, nFrames, frameOffset)
%PAPR_OTFS_MAP Sample layout of NFRAMES OTFS frames.
%   MAP = PAPR_OTFS_MAP(INFO, NFRAMES, FRAMEOFFSET) lays out frames
%   FRAMEOFFSET .. FRAMEOFFSET+NFRAMES-1 (0-based) of a burst that starts on
%   an NR subframe boundary. Frame f takes NR symbol slots f*N .. f*N+N-1;
%   its cyclic prefix is the sum of those slots' NR cyclic prefixes, so it
%   is longer when a frame holds the long CP that opens each half subframe.
%   Frame lengths therefore differ by a few samples from frame to frame.
%
%   MAP has fields (one entry per frame, 0-based sample offsets from the
%   start of the first frame in MAP):
%     start   - first sample of the frame (its cyclic prefix)
%     cpLen   - cyclic-prefix length
%     body    - first sample of the frame body (start + cpLen)
%     bodyLen - N * nfft, the same for every frame
%     len     - cpLen + bodyLen
%     total   - samples in all NFRAMES frames
%
%   See also PAPR_OTFS_CONFIG, PAPR_OTFS_FRAMES.

if nargin < 3 || isempty(frameOffset)
    frameOffset = 0;
end
N = info.N;
P = numel(info.cpPattern);
cpLen = zeros(nFrames, 1);
for f = 1:nFrames
    slots = (frameOffset + f - 1) * N + (0:N-1);
    cpLen(f) = sum(info.cpPattern(mod(slots, P) + 1));
end
bodyLen = N * info.nfft;
len = cpLen + bodyLen;
start = [0; cumsum(len(1:end-1))];
map = struct('start', start, 'cpLen', cpLen, 'body', start + cpLen, ...
    'bodyLen', bodyLen, 'len', len, 'total', sum(len));
end
