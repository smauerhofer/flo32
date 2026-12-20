`timescale 1ns/1ps
// cache_mix_tb.v: cache.v and sdram.v with everything at once (2026-12-20): the processor's
// random reads and writes (words, single bytes; few sets, so dirty lines go out all the
// time; right and wrong guesses for the early tag), the video unit's bursts, and the
// blitter reading and writing lines (with DQM) in the screen's region. Every word read by
// any of the three is checked, and at the end the SDRAM itself. More: -Pcache_mix_tb.OPS=250000.
//
//   make test-cache_mix          another run: iverilog -Pcache_mix_tb.SEED=2 ...
module cache_mix_tb;
  parameter CLK_MHZ=42; parameter OPS=30000; parameter SEED=1;
  reg clk=0; always #(500.0/CLK_MHZ) clk=~clk;
  reg reset=1, sel=0, we=0; reg [3:0] be=0; reg [22:0] a=0; reg [31:0] wd=0; wire [31:0] rd; wire [127:0] rl; wire rdy;
  reg [22:4] hint=0;
  reg vreq=0; reg [22:4] va=0; reg [6:0] vc=1; wire [31:0] vw; wire vv,vack;
  reg breq=0,bwe=0; reg [22:4] ba=0; reg [1:0] bc=1; wire bv,back,btake; wire [1:0] bwi; reg [127:0] bl=0; reg [15:0] bm=0; reg bfl=0; wire pend;
  wire c1,c2,c3,c4,c5,c6; wire [3:0] dqm; wire [10:0] sa; wire [1:0] sb; wire [31:0] dq;
  cache #(.CLK_MHZ(CLK_MHZ)) dut(.clk(clk),.clk_sdram(1'b0),.reset(reset),.cpu_sel(sel),.cpu_we(we),.cpu_be(be),.cpu_addr(a),.cpu_wdata(wd),.cpu_rdata(rd),.cpu_rline(rl),.cpu_ready(rdy),.hint_addr(hint),
   .vid_req(vreq),.vid_addr(va),.vid_count(vc),.vid_word(vw),.vid_valid(vv),.vid_ack(vack),
   .blit_req(breq),.blit_we(bwe),.blit_addr(ba),.blit_count(bc),.blit_valid(bv),.blit_ack(back),.blit_take(btake),.blit_wi(bwi),.blit_wdata(bl[32*bwi+:32]),.blit_be(bm[4*bwi+:4]),.blit_flush(bfl),.wc_pending(pend),
   .O_sdram_clk(c1),.O_sdram_cke(c2),.O_sdram_cs_n(c3),.O_sdram_ras_n(c4),.O_sdram_cas_n(c5),.O_sdram_wen_n(c6),.O_sdram_dqm(dqm),.O_sdram_addr(sa),.O_sdram_ba(sb),.IO_sdram_dq(dq));
  sdram_model chip(.clk(c1),.cke(c2),.cs_n(c3),.ras_n(c4),.cas_n(c5),.we_n(c6),.dqm(dqm),.addr(sa),.ba(sb),.dq(dq));
  function [20:0] ci(input [22:0] x); ci={x[11:10],x[22:12],x[9:2]}; endfunction
  reg [31:0] m[0:(1<<21)-1];            // what memory must hold, by word address
  integer i,k,n,err=0,s=SEED,s2=SEED+77,s3=SEED+99,done=0,blits=0,vids=0,bchk=0,maxw=0,ticks=0,w; reg [127:0] ln;
  // the CPU's region half: 0x7C0000..; the blitter writes lines of 0x7E0000.. ; the CPU also reads those after a blit
  task acc(input w_,input [22:0] x,input [3:0] b,input [31:0] d); begin
    if($random(s)&1) begin hint<=x[22:4]; if($random(s)&1) @(posedge clk); end else hint<=$random(s);
    sel<=1;we<=w_;a<=x;be<=w_?b:$random(s);wd<=d; w=0; @(posedge clk); while(rdy!==1) begin @(posedge clk); w=w+1; if(w>20000) begin $display("HANG at %h state %0d",x,dut.state);$finish;end end
    if(w>maxw&&$realtime>400000)maxw=w;
    if(!w_) begin
      if(rd!==m[x[22:2]]) begin err=err+1; if(err<9)$display("%t READ %h got %h want %h",$realtime,x,rd,m[x[22:2]]);end
      for(k=0;k<4;k=k+1) if(rl[32*k+:32]!==m[{x[22:4],k[1:0]}]) begin err=err+1; if(err<9)$display("%t LINE %h.%0d got %h want %h",$realtime,x,k,rl[32*k+:32],m[{x[22:4],k[1:0]}]);end
    end else for(k=0;k<4;k=k+1) if(b[k]) m[x[22:2]][8*k+:8]=d[8*k+:8];
    sel<=0; end endtask
  // a blit of one line, its result in m when the SDRAM has it; the CPU stays away from that line meanwhile
  reg [22:4] busy=0; reg bz=0;
  initial begin wait(!reset); repeat(12000) @(posedge clk);
    while(!done) begin
      repeat($random(s2)&63) @(posedge clk);
      ba<={11'b11111100000,2'b00,s2[5:0]}; @(posedge clk); busy=ba; bz=1; repeat(3) @(posedge clk);
      wait(!(sel && a[22:4]==busy)); @(posedge clk);
      bfl<=1; @(posedge clk); @(posedge clk); while(pend!==0) @(posedge clk); bfl<=0;
      if($random(s2)&1) begin bwe<=0;bc<=1;breq<=1; n=0; @(posedge clk); while(!back) begin @(posedge clk); end breq<=0; end
      bwe<=1; bl<={$random(s2),$random(s2),$random(s2),$random(s2)}; bm<=($random(s2)&3)?16'hFFFF:$random(s2); breq<=1;
      @(posedge clk); while(back!==1) @(posedge clk); breq<=0;
      for(i=0;i<16;i=i+1) if(bm[i]) m[{ba,i[3:2]}][8*i[1:0]+:8]=bl[8*i+:8];
      blits=blits+1; repeat(6) @(posedge clk); bz=0;
    end end
  // the blitter's reads must show what the CPU wrote (after the flush)
  integer bn=0; always @(posedge clk) if(breq&&!bwe) begin if(bv) begin if(vw!==m[{ba,bn[1:0]}]) begin err=err+1; if(err<9)$display("BLIT READ %h.%0d got %h want %h",ba,bn,vw,m[{ba,bn[1:0]}]);end bn=bn+1;bchk=bchk+1;end end else bn=0;
  // video: bursts of 40 units from a part of the region nobody writes (known pattern), checked
  integer vn; initial begin wait(!reset); repeat(12000)@(posedge clk); while(!done) begin repeat(300+($random(s3)&1023))@(posedge clk);
    va<={11'b11110000000,8'h00}+($random(s3)&3)*64; vc<=1+($random(s3)&63); vreq<=1; vn=0; @(posedge clk); while(vack!==1) begin if(vv) begin if(vw!==m[{va,2'b00}+vn]) begin err=err+1; if(err<9)$display("VIDEO %h+%0d got %h want %h",va,vn,vw,m[{va,2'b00}+vn]);end vn=vn+1;end @(posedge clk);end
    if(vv) begin if(vw!==m[{va,2'b00}+vn]) err=err+1; vn=vn+1; end vreq<=0; if(vn!=4*vc) begin err=err+1;$display("VIDEO COUNT %0d/%0d",vn,4*vc);end vids=vids+1; end end
  reg [22:0] x; reg [3:0] b; integer op,q; reg [22:0] last=0;
  initial begin
    for(i=0;i<(1<<21);i=i+1) begin m[i]=i*32'h9E3779B1; end
    for(i=0;i<(1<<21);i=i+1) chip.mem[ci({i[20:0],2'b00})]=m[i];
    repeat(4)@(posedge clk); reset<=0;
    for(op=0;op<OPS;op=op+1) begin
      q=$random(s)&15;
      if(q<5) x=($random(s)&23'h007FFF) | (($random(s)&3)<<20);
      else if(q<9) x=23'h7C0000+($random(s)&10'h3FF);                                     // screen, hot
      else if(q<11) x=23'h7E0000+($random(s)&10'h3FF);                                    // where the blitter works
      else if(q<13) x=last+4;                                                             // in a row
      else if(q<15) x=last;                                                               // the same again
      else x=23'h7C0000+($random(s)&17'h1FFFF);
      if(x[22:19]==4'hF && x[22:10]==13'h1E00) x=0;
      x[1:0]=0; if(bz && x[22:4]==busy) x=23'h001230; if(x>=23'h780000&&x<23'h7C0000) x=23'h7C0000;
      last=x; case($random(s)&3) 0,1:b=15; 2:b=1<<($random(s)&3); default:b=$random(s); endcase
      acc(($random(s)&7)<4,x,b,$random(s));
      if(($random(s)&3)==0) repeat($random(s)&7)@(posedge clk);
      if(($random(s)&4095)==0) repeat(700)@(posedge clk);
    end
    done=1; sel<=0; repeat(3000)@(posedge clk); n=0;
    for(i=23'h7C0000>>2;i<(23'h7E0400>>2);i=i+1) if(chip.mem[ci({i[20:0],2'b00})]!==m[i]) begin err=err+1;n=n+1; if(n<5)$display("SDRAM %h holds %h want %h",i*4,chip.mem[ci({i[20:0],2'b00})],m[i]);end
    for(i=0;i<8192;i=i+1) for(q=0;q<4;q=q+1) acc(0,(q<<20)|(i<<2),15,0);
    $display("%s seed %0d: %0d ops, %0d blits (%0d words read), %0d bursts, longest wait %0d, SDRAM r %0d w %0d, model errors %0d, at %0.2f ms",err||chip.errors?"FAIL":"PASS",SEED,OPS,blits,bchk,vids,maxw,chip.reads,chip.writes,chip.errors,$realtime/1e6);
    if(err) $display("  %0d errors",err); $finish; end
endmodule
