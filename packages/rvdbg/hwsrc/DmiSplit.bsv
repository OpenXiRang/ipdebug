package DmiSplit;

import Vector::*;
import SocketAbi::*;
import Tap::*;
import RegIf::*;
import Dtm::*;

// Orthogonal multi-hart Debug Module (n_harts targets) bound to L1 DmiIfc#(7).
interface HartDebugIfc;
  (* always_ready *) method Bool haltreq;
  (* always_ready *) method Bool resumereq;
  (* always_ready, always_enabled *) method Action status(Bool halted);
endinterface

interface DebugModuleIfc#(numeric type n_harts);
  interface DmiIfc#(7)                 dmi;
  interface Vector#(n_harts, HartDebugIfc) harts;
  interface RegManager#(32, 32)            sba;
  (* always_ready *) method Bool       dmactive;
  (* always_ready *) method Bit#(TMax#(1, TLog#(n_harts))) selectedHart;
endinterface

module mkDebugModule#(Integer resetId)(DebugModuleIfc#(n_harts))
    provisos (Add#(1, _h, n_harts), Log#(n_harts, hw), Add#(_h2, TMax#(1, hw), 10));
  Reg#(Bool)              act     <- mkReg(False);
  Reg#(Bit#(TMax#(1,hw))) hartsel <- mkReg(0);
  Vector#(n_harts, Reg#(Bool)) hreq   <- replicateM(mkReg(False));
  Vector#(n_harts, Reg#(Bool)) rreq   <- replicateM(mkReg(False));
  Vector#(n_harts, Wire#(Bool)) halted <- replicateM(mkDWire(False));
  Reg#(Bit#(32))          data0   <- mkReg(0);
  Reg#(Bit#(32))          rspD    <- mkReg(0);
  Reg#(Bool)              rspV    <- mkReg(False);

  Wire#(Bool)     reqV  <- mkDWire(False);
  Wire#(Bit#(7))  reqA  <- mkDWire(0);
  Wire#(Bit#(32)) reqD  <- mkDWire(0);
  Wire#(DmiOp)    reqOp <- mkDWire(DmiOpNop);

  rule dmi_step;
    Bool doDmi = (reqV && reqOp != DmiOpNop);
    rspV <= doDmi;
    if (doDmi) begin
      Bit#(TMax#(1, hw)) sel = hartsel;
      if (reqOp == DmiOpWrite) begin
        case (reqA)
          7'h04: data0 <= reqD;
          7'h10: begin
            act <= reqD[0] == 1;
            Bit#(TMax#(1, hw)) ns = truncate(reqD[25:16]);
            if (reqD[25:16] < fromInteger(valueOf(n_harts))) begin
              sel = ns;
              hartsel <= ns;
            end
            if (reqD[0] == 0) begin
              for (Integer i = 0; i < valueOf(n_harts); i = i + 1) begin
                hreq[i] <= False;
                rreq[i] <= False;
              end
            end else begin
              hreq[sel] <= reqD[31] == 1;
              rreq[sel] <= reqD[30] == 1;
            end
          end
        endcase
        rspD <= reqD;
      end else begin
        Bit#(32) rv = 0;
        case (reqA)
          7'h04: rv = data0;
          7'h10: rv = {2'b0, 1'b0, 1'b0, 2'b0, Bit#(10)'(zeroExtend(hartsel)), 15'b0, act ? 1'b1 : 1'b0};
          7'h11: begin
            Bool h = halted[sel];
            // dmstatus v0.13/1.0: anyhalted/allhalted, anyrunning/allrunning, version=2
            rv = {14'b0, 6'b0, !h ? 2'b11 : 2'b00, h ? 2'b11 : 2'b00, 4'b0, 4'd2};
          end
          7'h12: rv = fromInteger(resetId);
          default: rv = 0;
        endcase
        rspD <= rv;
      end
    end
  endrule

  Vector#(n_harts, HartDebugIfc) hv = newVector;
  for (Integer i = 0; i < valueOf(n_harts); i = i + 1) begin
    hv[i] = interface HartDebugIfc;
      method Bool haltreq   = hreq[i];
      method Bool resumereq = rreq[i];
      method Action status(Bool h);
        halted[i] <= h;
      endmethod
    endinterface;
  end

  interface dmi = interface DmiIfc;
    method Action req(Bool v, Bit#(7) a, Bit#(32) d, DmiOp op);
      reqV <= v; reqA <= a; reqD <= d; reqOp <= op;
    endmethod
    method Bool    ready    = True;
    method Bool    rspValid = rspV;
    method Bit#(32) rdata   = rspD;
    method DmiResp resp     = DmiRespOk;
  endinterface;
  interface harts = hv;
  interface sba = interface RegManager;
    method Bool valid = False;
    method RegReq#(32, 32) req = RegReq { addr: 0, write: False, wdata: 0, wstrb: 0 };
    method Action ready(Bool r); noAction; endmethod
    method Action resp(Bool v, RegRsp#(32) x); noAction; endmethod
  endinterface;
  method Bool dmactive = act;
  method Bit#(TMax#(1, hw)) selectedHart = hartsel;
endmodule


// Orthogonal IEEE 1149.1 JTAG DTM adapter driving L1 DmiIfc#(7) (decoupled from Debug Module).
module mkJtagDtm#(DmiIfc#(7) dmi, Bit#(32) idcode)(Jtag);
  Reg#(Bit#(3))  s1   <- mkReg(0);
  Reg#(Bit#(3))  s2   <- mkReg(0);
  Reg#(Bit#(1))  last <- mkReg(0);
  Reg#(Tap)      st   <- mkReg(Tlr);
  Reg#(Bit#(5))  ir   <- mkReg(5'h01);
  Reg#(Bit#(5))  irSh <- mkReg(0);
  Reg#(Bit#(41)) dr   <- mkReg(0);
  Reg#(Bit#(1))  tdoR <- mkReg(0);
  Reg#(Bit#(7))  addr <- mkReg(0);
  Reg#(Bit#(32)) data <- mkReg(0);
  Wire#(Bit#(3)) pad  <- mkBypassWire;

  Bit#(1) ck = s2[2];
  Bool    ms = s2[1] == 1;
  Bit#(1) di = s2[0];
  Bit#(32) dtmcs = {11'd0, 3'd0, 2'd0, 1'b0, 3'd0, 2'd0, 6'd7, 4'd1};
  Bit#(6) len = ir == 5'h11 ? 41 : ((ir == 5'h01 || ir == 5'h10) ? 32 : 1);
  Bit#(41) captured = case (ir)
    5'h01:   zeroExtend(idcode);
    5'h10:   zeroExtend(dtmcs);
    5'h11:   {addr, data, 2'b00};
    default: 0;
  endcase;

  rule tap_step;
    s1 <= pad; s2 <= s1; last <= ck;
    Bool doReq = False;
    Bit#(7) rA = 0; Bit#(32) rD = 0; DmiOp rOp = DmiOpNop;
    Maybe#(Bit#(32)) nextData = dmi.rspValid ? tagged Valid dmi.rdata : tagged Invalid;
    if (ck == 1 && last == 0) begin
      case (st)
        Tlr:   ir <= 5'h01;
        CapIr: irSh <= 5'b00001;
        ShIr:  irSh <= {di, irSh[4:1]};
        UpdIr: ir <= irSh;
        CapDr: dr <= captured;
        ShDr:  dr <= (dr >> 1) | (zeroExtend(di) << (len - 1));
        UpdDr:
          if (ir == 5'h10 && dr[17] == 1) begin
            addr <= 0; nextData = tagged Valid 0;
          end else if (ir == 5'h11 && (dr[1:0] == 1 || dr[1:0] == 2)) begin
            doReq = True; rA = dr[40:34]; rD = dr[33:2];
            rOp = dr[1:0] == 2 ? DmiOpWrite : DmiOpRead;
            addr <= dr[40:34];
            if (dr[1:0] == 2) nextData = tagged Valid dr[33:2];
          end
      endcase
      st <= advance(st, ms);
    end else if (ck == 0 && last == 1)
      tdoR <= st == ShIr ? irSh[0] : (st == ShDr ? dr[0] : 0);
    if (nextData matches tagged Valid .nd) data <= nd;
    dmi.req(doReq, rA, rD, rOp);
  endrule

  method Action pins(Bit#(1) tck, Bit#(1) tms, Bit#(1) tdi);
    pad <= {tck, tms, tdi};
  endmethod
  method Bit#(1) tdo = tdoR;
endmodule

endpackage

