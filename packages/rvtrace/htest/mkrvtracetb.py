"""RVTrace behavioral testbench: Sync packet, branch history accumulation, indirect target, IRQ."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
fd = int(k.get("fifoDepth", 32))
bh = bool(k.get("branchHist", True))

(out / f"Rvtrace{label}Tb.bsv").write_text(f'''package Rvtrace{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Rvtrace::*;

(* synthesize *)
module mkRvtrace{label}Tb(Empty);
  RvtraceIfc#(8, 32, {fd}) dut <- mkRvtrace(RvtraceCfg {{ branchHist: {str(bh).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h7, wstrb: 4'hF }});
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h8000_1234, wstrb: 4'hF }});
      end
      3: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h0C, write: True, wdata: 32'h1, wstrb: 4'hF }}); // Sync packet
      end
      5: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h0C, write: True, wdata: 32'h6, wstrb: 4'hF }}); // direct branch taken
      end
      7: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'h0004_5678, wstrb: 4'hF }});
      end
      8: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h0C, write: True, wdata: 32'h3, wstrb: 4'hF }}); // indirect packet
      end
      10: begin
        let p0 <- dut.regs.access(RegReq {{ addr: 8'h14, write: False, wdata: 0, wstrb: 4'hF }});
        let ho <- dut.regs.access(RegReq {{ addr: 8'h18, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || p0.rdata != 32'h1000_1234 || ({str(bh).title()} && ho.rdata != 32'h3)) begin
          $display("FAIL rvtrace p0=%08h hist=%08h irq=%b", p0.rdata, ho.rdata, irqObs);
          failNow = True;
        end
      end
      default: if (step >= 12) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS RvtraceTb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
