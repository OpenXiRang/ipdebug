package Rvtrace;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import RvtraceRegs::*;
import TracePkt::*;

typedef struct {
  Bool branchHist;
} RvtraceCfg;

interface RvtraceIfc#(numeric type aw, numeric type dw, numeric type fifoDepth);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

module mkRvtrace#(RvtraceCfg cfg)(RvtraceIfc#(aw, dw, fifoDepth))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  RvtraceRegsIfc#(aw, dw) r <- mkRvtraceRegs;

  Integer nDepth = valueOf(fifoDepth);
  Vector#(fifoDepth, Reg#(Bit#(32))) pktMem <- replicateM(mkConfigReg(0));
  Reg#(Bit#(8))  pktCntR  <- mkConfigReg(0);
  Reg#(Bit#(8))  dropCntR <- mkConfigReg(0);
  Reg#(Bit#(32)) histR    <- mkConfigReg(32'h1);
  Reg#(Bool)     hasPktR  <- mkConfigReg(False);
  Reg#(Bool)     dropR    <- mkConfigReg(False);

  Reg#(Bool)     retP[2]  <- mkCReg(2, False);
  Reg#(Bit#(8))  retV[2]  <- mkCReg(2, 0);

  Bit#(32) curPkt = 0;
  for (Integer i = 0; i < nDepth; i = i + 1)
    if (r.rd_idx == fromInteger(i)) curPkt = pktMem[i];

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) nd16 = fromInteger(nDepth);
    r.arch_id_in(32'h0600_0079);
    r.cap_in({ 15'b0, pack(cfg.branchHist), nd16 });
    r.version_in(32'h0001_0000);
    r.pkt_out_in(curPkt);
    r.hist_out_in(cfg.branchHist ? histR : 0);
    r.sts_in({ 8'b0, dropCntR, pktCntR, 6'b0, pack(dropR), pack(hasPktR) });
  endrule

  rule step_trace;
    if (r.ctrl[3] == 1'b1) begin
      pktCntR <= 0; dropCntR <= 0; histR <= 32'h1; hasPktR <= False; dropR <= False;
    end else if (retP[0]) begin
      retP[0] <= False;
      Bit#(2) evType = retV[0][1:0];
      Bit#(1) taken  = retV[0][2];
      let built = rvtBuildPacket(cfg.branchHist, r.ctrl[1] == 1'b1, evType, taken, r.pc_in, r.target_in, histR);
      Bool emitNow = tpl_1(built);
      Bit#(32) pkt = tpl_2(built);
      histR       <= tpl_3(built);
      if (emitNow) begin
        if (pktCntR < fromInteger(nDepth)) begin
          for (Integer i = 0; i < nDepth; i = i + 1)
            if (pktCntR == fromInteger(i)) pktMem[i] <= pkt;
          pktCntR <= pktCntR + 1;
          hasPktR <= True;
        end else begin
          dropCntR <= dropCntR + 1;
          dropR    <= True;
        end
      end
    end
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write && a == 8'h0C && r.ctrl[0] == 1'b1) begin
        Bit#(32) v = truncate(req.wdata);
        if (v[1:0] != 2'b00) begin
          retP[1] <= True;
          retV[1] <= v[7:0];
        end
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  method Bool irq = (hasPktR || dropR) && (r.ctrl[2] == 1'b1);
endmodule

endpackage
