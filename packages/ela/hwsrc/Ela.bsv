package Ela;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import ElaRegs::*;
import TrigMatch::*;

typedef struct {
  Bool rle;
} ElaCfg;

interface ElaPins;
  (* always_ready, always_enabled, prefix = "" *)
  method Action probeSrc((* port = "probe_in" *) Bit#(32) v);
endinterface

interface ElaIfc#(numeric type aw, numeric type dw, numeric type depth);
  interface RegIf#(aw, dw) regs;
  interface ElaPins        pins;
  (* always_ready *) method Bool irq;
endinterface

module mkEla#(ElaCfg cfg)(ElaIfc#(aw, dw, depth))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  ElaRegsIfc#(aw, dw) r <- mkElaRegs;

  Integer nDepth = valueOf(depth);
  Vector#(depth, Reg#(Bit#(32))) bufDat <- replicateM(mkConfigReg(0));
  Vector#(depth, Reg#(Bit#(16))) bufRle <- replicateM(mkConfigReg(0));

  Wire#(Bit#(32)) probeW <- mkDWire(0);

  Reg#(Bool)     irqEnR  <- mkConfigReg(False);
  Reg#(Bool)     armedR  <- mkConfigReg(False);
  Reg#(Bool)     trigR   <- mkConfigReg(False);
  Reg#(Bool)     doneR   <- mkConfigReg(False);
  Reg#(Bit#(8))  wrPtrR  <- mkConfigReg(0);
  Reg#(Bit#(32)) postLfR <- mkConfigReg(0);
  Reg#(Bit#(32)) lastDatR <- mkConfigReg(0);
  Reg#(Bool)     hasLastR <- mkConfigReg(False);

  Reg#(Bool)     armP[2]     <- mkCReg(2, False);
  Reg#(Bool)     swTrigP[2]  <- mkCReg(2, False);
  Reg#(Bool)     clrP[2]     <- mkCReg(2, False);
  Reg#(Bool)     injP[2]     <- mkCReg(2, False);
  Reg#(Bit#(32)) injVal[2]   <- mkCReg(2, 0);

  Bit#(32) curRdDat = 0;
  Bit#(16) curRdRle = 0;
  for (Integer i = 0; i < nDepth; i = i + 1) begin
    if (r.rd_idx == fromInteger(i)) begin
      curRdDat = bufDat[i];
      curRdRle = bufRle[i];
    end
  end

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) d16 = fromInteger(nDepth);
    r.arch_id_in(32'h0600_0062);
    r.cap_in({ 15'b0, pack(cfg.rle), d16 });
    r.version_in(32'h0001_0000);
    r.sts_in({ 16'b0, wrPtrR, 5'b0, pack(doneR), pack(trigR), pack(armedR) });
    r.rd_data_in(curRdDat);
    r.rd_meta_in(cfg.rle ? zeroExtend(curRdRle) : 0);
  endrule

  rule step_ela;
    if (clrP[0]) begin
      clrP[0]     <= False;
      armP[0]     <= False;
      swTrigP[0]  <= False;
      injP[0]     <= False;
      armedR      <= False;
      trigR       <= False;
      doneR       <= False;
      wrPtrR      <= 0;
      postLfR     <= 0;
      hasLastR    <= False;
    end else if (armP[0]) begin
      armP[0]  <= False;
      injP[0]  <= False;
      armedR   <= True;
      trigR    <= False;
      doneR    <= False;
      wrPtrR   <= 0;
      postLfR  <= r.post_cnt;
      hasLastR <= False;
    end else begin
      Bool forceTrig = swTrigP[0];
      if (swTrigP[0]) swTrigP[0] <= False;
      Bool doInj = injP[0];
      Bit#(32) smp = doInj ? injVal[0] : probeW;
      if (injP[0]) injP[0] <= False;

      if (armedR && !doneR) begin
        Bool rleHit = elaRleCanMerge(cfg.rle, hasLastR, smp, lastDatR, wrPtrR);
        if (rleHit) begin
          Bit#(8) lastIdx = wrPtrR - 1;
          for (Integer i = 0; i < nDepth; i = i + 1) begin
            if (lastIdx == fromInteger(i)) bufRle[i] <= bufRle[i] + 1;
          end
        end else if (wrPtrR < fromInteger(nDepth)) begin
          for (Integer i = 0; i < nDepth; i = i + 1) begin
            if (wrPtrR == fromInteger(i)) begin
              bufDat[i] <= smp;
              bufRle[i] <= 1;
            end
          end
          wrPtrR   <= wrPtrR + 1;
          lastDatR <= smp;
          hasLastR <= True;
        end

        Bool maskHit = elaMaskMatch(smp, r.trig_mask, r.trig_val);
        if (!trigR) begin
          if (forceTrig || maskHit) begin
            trigR <= True;
            if (postLfR == 0) begin
              doneR  <= True;
              armedR <= False;
            end else begin
              postLfR <= postLfR - 1;
            end
          end
        end else begin
          if (postLfR == 0 || (wrPtrR + 1 >= fromInteger(nDepth))) begin
            doneR  <= True;
            armedR <= False;
          end else begin
            postLfR <= postLfR - 1;
          end
        end
      end
    end
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write) begin
        Bit#(32) v = truncate(req.wdata);
        if (a == 8'h00) begin
          irqEnR <= (v[3] == 1'b1);
          if (v[2] == 1'b1) clrP[1] <= True;
          else if (v[0] == 1'b1) armP[1] <= True;
          if (v[1] == 1'b1 && v[2] == 1'b0) swTrigP[1] <= True;
        end else if (a == 8'h14) begin
          injP[1]   <= True;
          injVal[1] <= v;
        end
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  interface ElaPins pins;
    method Action probeSrc(Bit#(32) v); probeW <= v; endmethod
  endinterface

  method Bool irq = doneR && irqEnR;
endmodule

endpackage
