package JtagMaster;

// Host-side JTAG and SWD transport master for debug testbenches and SoC bring-up.
// Generates IEEE 1149.1 TCK/TMS/TDI waveforms and supports ADIv5 JTAG<->SWD line-reset switching.

export JtagHostPins(..);
export JtagMasterIfc(..);
export mkJtagMaster;
export swdHeaderParity;
export swdDataParity;

interface JtagHostPins;
  (* always_ready, result = "tck" *) method Bit#(1) tck;
  (* always_ready, result = "tms" *) method Bit#(1) tms;
  (* always_ready, result = "tdi" *) method Bit#(1) tdi;
  (* always_ready, always_enabled, prefix = "" *)
  method Action tdo((* port = "tdo" *) Bit#(1) v);
endinterface

interface JtagMasterIfc;
  interface JtagHostPins pins;
  method Action start(Bit#(4) halfPeriod, Bit#(7) len, Bit#(64) tmsSeq, Bit#(64) tdiSeq);
  method Action tmsReset(Bit#(4) halfPeriod);
  method Action swdToJtag(Bit#(4) halfPeriod);
  method Action jtagToSwd(Bit#(4) halfPeriod);
  method Bool busy;
  method Bit#(64) rxData;
endinterface

function Bit#(1) swdHeaderParity(Bit#(4) apndp_rnw_a23);
  return apndp_rnw_a23[0] ^ apndp_rnw_a23[1] ^ apndp_rnw_a23[2] ^ apndp_rnw_a23[3];
endfunction

function Bit#(1) swdDataParity(Bit#(32) d);
  return ^d;
endfunction

module mkJtagMaster(JtagMasterIfc);
  Reg#(Bool)     active  <- mkReg(False);
  Reg#(Bit#(4))  halfR   <- mkReg(4);
  Reg#(Bit#(4))  cntR    <- mkReg(0);
  Reg#(Bit#(1))  tckR    <- mkReg(0);
  Reg#(Bit#(1))  tmsR    <- mkReg(1);
  Reg#(Bit#(1))  tdiR    <- mkReg(0);
  Reg#(Bit#(7))  remR    <- mkReg(0);
  Reg#(Bit#(7))  idxR    <- mkReg(0);
  Reg#(Bit#(64)) tmsSh   <- mkReg(0);
  Reg#(Bit#(64)) tdiSh   <- mkReg(0);
  Reg#(Bit#(64)) rxR     <- mkReg(0);
  Reg#(Bit#(2))  seqPhase <- mkReg(0);
  Reg#(Bit#(16)) seqWord  <- mkReg(0);
  Wire#(Bit#(1)) tdoW    <- mkBypassWire;

  rule tick (active);
    if (cntR == 0) begin
      if (tckR == 0) begin
        tckR <= 1;
        cntR <= halfR;
        rxR[idxR[5:0]] <= tdoW;
      end else begin
        tckR <= 0;
        cntR <= halfR;
        if (remR <= 1) begin
          if (seqPhase == 1) begin
            // Phase 1 -> Phase 2: 16-bit SWD/JTAG switching magic word on TMS
            seqPhase <= 2;
            remR <= 16;
            idxR <= 0;
            tmsSh <= zeroExtend(seqWord);
            tdiSh <= 0;
            tmsR <= seqWord[0];
            tdiR <= 0;
          end else if (seqPhase == 2) begin
            // Phase 2 -> Phase 3: 50-cycle line reset
            seqPhase <= 0;
            remR <= 50;
            idxR <= 0;
            tmsSh <= 64'hFFFF_FFFF_FFFF_FFFF;
            tdiSh <= 0;
            tmsR <= 1;
            tdiR <= 0;
          end else begin
            active <= False;
          end
        end else begin
          Bit#(64) ntms = tmsSh >> 1;
          Bit#(64) ntdi = tdiSh >> 1;
          tmsSh <= ntms;
          tdiSh <= ntdi;
          tmsR  <= ntms[0];
          tdiR  <= ntdi[0];
          remR  <= remR - 1;
          idxR  <= idxR + 1;
        end
      end
    end else begin
      cntR <= cntR - 1;
    end
  endrule

  interface JtagHostPins pins;
    method Bit#(1) tck = tckR;
    method Bit#(1) tms = tmsR;
    method Bit#(1) tdi = tdiR;
    method Action tdo(Bit#(1) v);
      tdoW._write(v);
    endmethod
  endinterface

  method Action start(Bit#(4) halfPeriod, Bit#(7) len, Bit#(64) tmsSeq, Bit#(64) tdiSeq) if (!active);
    Bit#(4) h = halfPeriod == 0 ? 1 : halfPeriod;
    halfR    <= h;
    cntR     <= h;
    tckR     <= 0;
    tmsR     <= tmsSeq[0];
    tdiR     <= tdiSeq[0];
    tmsSh    <= tmsSeq;
    tdiSh    <= tdiSeq;
    remR     <= len == 0 ? 1 : len;
    idxR     <= 0;
    rxR      <= 0;
    seqPhase <= 0;
    active   <= True;
  endmethod

  method Action tmsReset(Bit#(4) halfPeriod) if (!active);
    Bit#(4) h = halfPeriod == 0 ? 1 : halfPeriod;
    halfR    <= h;
    cntR     <= h;
    tckR     <= 0;
    tmsR     <= 1;
    tdiR     <= 0;
    tmsSh    <= 64'h1F;
    tdiSh    <= 0;
    remR     <= 5;
    idxR     <= 0;
    rxR      <= 0;
    seqPhase <= 0;
    active   <= True;
  endmethod

  method Action swdToJtag(Bit#(4) halfPeriod) if (!active);
    Bit#(4) h = halfPeriod == 0 ? 1 : halfPeriod;
    halfR    <= h;
    cntR     <= h;
    tckR     <= 0;
    tmsR     <= 1;
    tdiR     <= 0;
    tmsSh    <= 64'hFFFF_FFFF_FFFF_FFFF;
    tdiSh    <= 0;
    remR     <= 50;
    idxR     <= 0;
    rxR      <= 0;
    seqPhase <= 1;
    seqWord  <= 16'hE73C;
    active   <= True;
  endmethod

  method Action jtagToSwd(Bit#(4) halfPeriod) if (!active);
    Bit#(4) h = halfPeriod == 0 ? 1 : halfPeriod;
    halfR    <= h;
    cntR     <= h;
    tckR     <= 0;
    tmsR     <= 1;
    tdiR     <= 0;
    tmsSh    <= 64'hFFFF_FFFF_FFFF_FFFF;
    tdiSh    <= 0;
    remR     <= 50;
    idxR     <= 0;
    rxR      <= 0;
    seqPhase <= 1;
    seqWord  <= 16'hE79E;
    active   <= True;
  endmethod

  method Bool busy = active;
  method Bit#(64) rxData = rxR;
endmodule

endpackage
