"""ELA behavioral testbench: masked pattern trigger, post-trigger window, RLE check, IRQ."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
depth = int(k.get("depth", 32))
rle = bool(k.get("rle", False))

(out / f"Ela{label}Tb.bsv").write_text(f'''package Ela{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Ela::*;

(* synthesize *)
module mkEla{label}Tb(Empty);
  ElaIfc#(8, 32, {depth}) dut <- mkEla(ElaCfg {{ rle: {str(rle).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule drive_pins;
    dut.pins.probeSrc(32'h0000_BEEF);
  endrule

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h0000_FFFF, wstrb: 4'hF }});
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'h0000_BEEF, wstrb: 4'hF }});
      end
      3: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h0C, write: True, wdata: 32'd2, wstrb: 4'hF }});
      end
      4: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h9, wstrb: 4'hF }}); // arm + irq_en
      end
      10: begin
        let sts <- dut.regs.access(RegReq {{ addr: 8'h10, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || sts.rdata[2:1] != 2'b11 || sts.rdata[15:8] == 0) begin
          $display("FAIL ela sts=%08h irq=%b", sts.rdata, irqObs);
          failNow = True;
        end
      end
      11: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h18, write: True, wdata: 32'd0, wstrb: 4'hF }});
      end
      12: begin
        let rd <- dut.regs.access(RegReq {{ addr: 8'h1C, write: False, wdata: 0, wstrb: 4'hF }});
        let rm <- dut.regs.access(RegReq {{ addr: 8'h20, write: False, wdata: 0, wstrb: 4'hF }});
        if (rd.rdata != 32'h0000_BEEF || ({str(rle).title()} && rm.rdata < 2)) begin
          $display("FAIL rd=%08h rle=%0d", rd.rdata, rm.rdata);
          failNow = True;
        end
      end
      default: if (step >= 14) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS ElaTb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
