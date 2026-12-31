######################################################################
##        Copyright (c) 2022 Carsten Wulff Software, Norway
## ###################################################################
## Created       : wulff at 2022-4-27
## ###################################################################
##  The MIT License (MIT)
##
##  Permission is hereby granted, free of charge, to any person obtaining a copy
##  of this software and associated documentation files (the "Software"), to deal
##  in the Software without restriction, including without limitation the rights
##  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
##  copies of the Software, and to permit persons to whom the Software is
##  furnished to do so, subject to the following conditions:
##
##  The above copyright notice and this permission notice shall be included in all
##  copies or substantial portions of the Software.
##
##  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
##  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
##  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
##  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
##  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
##  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
##  SOFTWARE.
##
######################################################################


PRCELL = ${PREFIX}${CELL}

PDKPATH=${PDK_ROOT}/sky130A

.PHONY: drc lvs lpe gds cdl xsch ant lplot precheck ttpins preflight matchports fixbbox xor diff


#----------------------------------------------------------------------------
# Figure out what where running on
#----------------------------------------------------------------------------
UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
ECHO=echo
endif

ifeq ($(UNAME_S),Linux)

#- Seems to be a difference between centos and ubuntu here. Ubuntu does not like echo -e
ifeq ($(shell lsb_release -si),Ubuntu)
ECHO=echo
else
ECHO=echo -e
endif
endif

#----------------------------------------------------------------------------
# VERIFICATION
#----------------------------------------------------------------------------
LMAG=../design/${LIB}
NCELL=${LMAG}/${PRCELL}
MCELL=${NCELL}.mag

#- Options
OPT?=

SUB=BULKN

BUILD=../design/


CICEXCLUDE?=""

#- Cicpy
CICPY=cicpy

#- Ciccreator
CICDIR=../../ciccreator
ifneq "$(wildcard $(CICDIR) )" ""
CIC=${CICDIR}/bin/cic
CICGUI=${CICDIR}/bin/cic-gui
else
CIC=cic
CICGUI=cic-gui
endif

CICVIEWS =  --spice --verilog --xschem --magic

RDIR=2>&1


define TECH_HELP
*****************************************************************
                 Technology make system
******************************************************************
I know I will forget, so I write everything down in a Makefile

The command 'make' reads a Makefile, and runs the first command.

You can specify the commands by adding them after 'make'
, for example 'make help' prints this text

Most commands in this Makefile use two parameters, LIB, and CELL.
For example:

	make xsch LIB=RPLY_EX0_SKY130NM CELL=RPLY_EX0

generates a netlist from schematic in xsch/RPLY_EX0.spice

To see what a make command does, add a '-n' option
For example:
	make xsch LIB=RPLY_EX0_SKY130NM CELL=RPLY_EX0 -n

Outputs:
	test -d xsch || mkdir xsch
	xschem -q -x -b -s -n ../design/RPLY_EX0_SKY130NM/RPLY_EX0.sch

Commands:
   gds    Generate GDSII from layout
   xsch   Generate spice netlist from schematic
   cdl    Generate spice netlist from schematic for LVS
   lvs   Run Layout Versus Schematic
   drc    Run Design Rule Checks
   ttpins Check TinyTapeout top level ports against tt/tt_block_1x1_pg.def
          make ttpins CELL=tt_um_<name>
   doc    Use pandoc to convert README.md into README.html
   xview  Start Xschem
   xor    Compare two GDS files with klayout, writing the differences to a GDS
          make xor GDS1=a.gds GDS2=b.gds
   diff   Same comparison as xor, but just report IDENTICAL/DIFFERENT
          make diff GDS1=a.gds GDS2=b.gds
endef

export TECH_HELP

help:
	@echo "$${TECH_HELP}"



ip:
	-test -f ../cic/ip.py && python3 ../cic/ip.py
	cd ${BUILD};${CIC}  --I ../cic ../cic/ip.json  ../cic/sky130.tech ${LIB} ${CICOPT}
	cd ${BUILD}; ${CICPY}  transpile ${LIB}.cic ../cic/sky130.tech ${LIB}  ${CICVIEWS} --smash "(P|N)CHIOA" --exclude ${CICEXCLUDE}
	-test -f ../cic/post.py && python3 ../cic/post.py

mag:
	cicpy sch2mag ${LIB} ${CELL} ${OPT}

view:
	@cd ${BUILD}; ${CICGUI} ${LIB}.cic ../cic/sky130.tech

gds:
	test -d gds || mkdir gds
	${ECHO} "load ${NCELL}.mag\ncalma write gds/${PRCELL}.gds \nquit" > gds/${PRCELL}.tcl
	magic -noconsole -dnull gds/${PRCELL}.tcl > gds/${PRCELL}.log  ${RDIR}

lplot:
	test -d lplot || mkdir lplot
	test -f gds/${PRCELL}.gds || $(MAKE) gds
	python3 ../tech/magic/render_gds.py gds/${PRCELL}.gds lplot/${PRCELL}.svg > lplot/${PRCELL}.log 2>&1


xsch:
	@test -d xsch || mkdir xsch
	-xschem -q -x -b -s -n ../design/${LIB}/${CELL}.sch -l xsch/xsch_${CELL}.log
	cp xsch/${CELL}.spice xsch/${CELL}.spice.bak
	cat xsch/${CELL}.spice.bak | perl ../tech/script/fixsubckt > xsch/${CELL}.spice
	-rm xsch/${CELL}.spice.bak

ver:
	@test -d xsch  && cd xsch &&  ../../tech/script/genver ${CELL}.spice ${CELL}



#- ${CURDIR}, NOT ${PWD}. Make exports PWD as the directory it was
#- INVOKED from, so under `make -C work cdl` -- which is how every
#- check runs -- this wrote the netlist to <ip>/cdl/ while lvs reads
#- work/cdl/. xschem then failed on the missing directory with exit 10,
#- the `-` prefix swallowed it, and lvs compared whatever netlist was
#- last left in work/cdl/. Measured in lelo_temp_sky130a:
#- work/cdl/LELO_TEMP.spice was four days stale while `make check`
#- reported a verdict on it every day.
#-
#- THE GUARD IS THE ARTEFACT, NOT THE EXIT CODE. xschem exits 10 on a
#- SUCCESSFUL headless netlist (measured: exit 10, netlist written,
#- every time), which is why the `-` is here and why it hid the bug
#- above. So delete the netlist first, tolerate the exit code, then
#- require the file. A run that writes nothing stops the build instead
#- of leaving lvs to compare a stale one.
cdl:
	@test -d cdl || mkdir cdl
	@rm -f cdl/${PRCELL}.spice
	-xschem -q -x -b -s --tcl "set lvs_netlist 1; set netlist_dir ${CURDIR}/cdl/; set bus_replacement_char {[]};" -n ../design/${LIB}/${PRCELL}.sch
	@test -s cdl/${PRCELL}.spice || { echo "cdl: xschem wrote no netlist for ${PRCELL}; lvs would have compared a stale one"; exit 1; }


#--------------------------------------------------------------------------------------
#- LVS commands
#--------------------------------------------------------------------------------------

# Mixed-signal designs define VERILOG_FILE (e.g. VERILOG_FILE=../rtl/foo.pnl.v)
# in the IP Makefile. When set, the digital block is only defined in that
# gate-level verilog, so it must be read into the *source* netlist -- otherwise
# netgen sees an undefined subcircuit, creates an empty placeholder, and the top
# cell fails pin matching on the resulting port symmetry. Reading the verilog
# (plus the sky130 standard-cell spice it instantiates) fills in the real
# devices so LVS can match.
define LVS_NETGEN_TCL
set layout [readnet spice lvs/${PRCELL}.spi]
set source [readnet spice cdl/${PRCELL}.spice]
readnet spice ${PDKPATH}/libs.ref/sky130_fd_sc_hd/spice/sky130_fd_sc_hd.spice $$source
readnet verilog ${VERILOG_FILE} $$source
lvs "$$layout ${PRCELL}" "$$source ${PRCELL}" ${PDKPATH}/libs.tech/netgen/sky130A_setup.tcl lvs/${PRCELL}_lvs.log > lvs/${PRCELL}_netgen_lvs.log
endef
export LVS_NETGEN_TCL

#- Which extraction recipe feeds netgen. lvs.tcl extracts hierarchically,
#- lvsflat.tcl flattens at netlist level so tap-less leaf cells and
#- cross-cell connectivity are judged by geometry. Set in the IP's
#- work/Makefile, e.g. LVSTCL=lvsflat.tcl
LVSTCL?=lvs.tcl

#- Which netgen setup drives the comparison, in `lvs` and in the check
#- that ends `lpe` and `lper`. Override to layer project specific
#- tolerances on top of the PDK setup. For one of them only, scope it in
#- the IP's work/Makefile: `lpe: NETGENSETUP = my_lpe_setup.tcl`
NETGENSETUP?=${PDKPATH}/libs.tech/netgen/sky130A_setup.tcl

xlvs:
	test -d lvs || mkdir lvs
	cat ../tech/magic/${LVSTCL}|perl -pe 's#{PATH}#${LMAG}#ig;s#{CELL}#${PRCELL}#ig;' > lvs/${PRCELL}_spi.tcl
	magic -noconsole -dnull lvs/${PRCELL}_spi.tcl > lvs/${PRCELL}_spi.log ${RDIR}
ifdef VERILOG_FILE
	echo "$$LVS_NETGEN_TCL" > lvs/${PRCELL}_netgen.tcl
	netgen -batch source lvs/${PRCELL}_netgen.tcl
else
	netgen -batch lvs "lvs/${PRCELL}.spi ${PRCELL}"  "cdl/${PRCELL}.spice ${PRCELL}" ${NETGENSETUP} lvs/${PRCELL}_lvs.log > lvs/${PRCELL}_netgen_lvs.log
endif
	cat lvs/${PRCELL}_lvs.log | ../tech/script/checklvs ${PRCELL} ${OPT}

xflvs:
	@test -d lvs || mkdir lvs
	cat ../tech/magic/lvsf.tcl|perl -pe 's#{PATH}#${LMAG}#ig;s#{CELL}#${PRCELL}#ig;' > lvs/${PRCELL}_spi.tcl
	magic -noconsole -dnull lvs/${PRCELL}_spi.tcl > lvs/${PRCELL}_spi.log ${RDIR}
	netgen -batch lvs "lvs/${PRCELL}.spi ${PRCELL}"  "cdl/${PRCELL}.spice ${PRCELL}" ${PDKPATH}/libs.tech/netgen/sky130A_setup.tcl lvs/${PRCELL}_lvs.log > lvs/${PRCELL}_netgen_lvs.log
	cat lvs/${PRCELL}_lvs.log | ../tech/script/checklvs ${PRCELL} ${OPT}

# Renumber the layout's port indices so the extracted netlist pin order matches
# the schematic .subckt (cdl). Only the 'port N' indices in the .mag change.
# Dry-run by default; apply with:  make matchports MPOPT=--apply
# Reload the cell in magic and re-run lvs afterwards.
matchports: cdl
	python3 ../tech/py/matchports.py --mag ${LMAG}/${PRCELL}.mag --ref cdl/${PRCELL}.spice ${MPOPT}

# Fix the FIXED_BBOX property of every cell in design/${LIB} to match its true
# geometric bounding box (read from magic). The top tile cell (${PRCELL}) is
# left untouched so its fixed tile size is preserved. Only LIB mags are written.
# Dry-run by default; apply with:  make fixbbox BBOPT=--apply
fixbbox:
	python3 ../tech/script/fixbbox ${LMAG} ${PRCELL} ${BBOPT}

lvs: xlvs

#--------------------------------------------------------------------------------------
#- Run DRC
#--------------------------------------------------------------------------------------
drc:
	@test -d drc || mkdir drc
	cat ../tech/magic/drc.tcl|perl -pe 's#{PATH}#${LMAG}#ig;s#{CELL}#${PRCELL}#ig;'> drc/${PRCELL}_drc.tcl
	@magic -noconsole -dnull drc/${PRCELL}_drc.tcl > drc/${PRCELL}_drc.log ${RDIR}
	@tail -n 1 drc/${PRCELL}_drc.log| perl -ne "\$$exit = 0;use Term::ANSIColor;print(sprintf(\"%-40s\t[ \",${PRCELL}));if(m/:\s+0\n/ig){print(color('green').'DRC OK  '.color('reset'));}else{print(color('red').'DRC FAIL'.color('reset'));\$$exit = 1;};print(\" ]\n\");exit \$$exit;" || tail -n 10 drc/${PRCELL}_drc.log

kdrc:
	@test -d drc || mkdir drc
	@-rm drc/${PRCELL}_drc.xml
	klayout -b -r ${PDK_ROOT}/sky130A/libs.tech/klayout/drc/sky130A_mr.drc  -rd input=gds/${PRCELL}.gds -rd topcell=${PRCELL} -rd report=../drc/${PRCELL}_drc.xml -rd thr=8 -rd feol=true -rd beol=true -rd offgrid=true  >& drc/${PRCELL}_kdrc.log
	@python3 ../tech/script/checkkdrc drc/${PRCELL}_drc.xml ${PRCELL} || true

#--------------------------------------------------------------------------------------
#- Compare two GDS files geometrically (klayout's strmxor)
#--------------------------------------------------------------------------------------
#- `diff` is the fast yes/no check: exit status only, nothing written, good for
#- CI gating two GDS exports of what should be the same layout.
#- `xor` is the same comparison but also writes the per-layer XOR result as a
#- GDS so the differences can be loaded into klayout/magic and inspected.
XOROPT?=
XORNAME?=${PRCELL}

xor:
	@test -n "${GDS1}" -a -n "${GDS2}" || { echo "usage: make xor GDS1=<a.gds> GDS2=<b.gds>"; exit 1; }
	@test -d xor || mkdir xor
	strmxor ${XOROPT} ${GDS1} ${GDS2} xor/${XORNAME}_xor.gds
	@echo "xor: differences (if any) written to xor/${XORNAME}_xor.gds"

diff:
	@test -n "${GDS1}" -a -n "${GDS2}" || { echo "usage: make diff GDS1=<a.gds> GDS2=<b.gds>"; exit 1; }
	@strmxor --silent ${XOROPT} ${GDS1} ${GDS2} \
		&& echo "${XORNAME}: GDS IDENTICAL" \
		|| { echo "${XORNAME}: GDS DIFFERENT"; exit 1; }

#--------------------------------------------------------------------------------------
#- Antenna
##--------------------------------------------------------------------------------------

ant:
	@test -d ant || mkdir ant
	cat ../tech/magic/antenna.tcl |perl -pe 's#{PATH}#${LMAG}#ig;s#{CELL}#${PRCELL}#ig;'  > ant/${PRCELL}_ant.tcl
	@magic -noconsole -dnull ant/${PRCELL}_ant.tcl > ant/${PRCELL}_ant.log ${RDIR}
	../tech/script/checkant ant/${PRCELL}_ant.log

antf:
	@test -d ant || mkdir ant
	cat ../tech/magic/antenna_flat.tcl |perl -pe 's#{PATH}#${LMAG}#ig;s#{CELL}#${PRCELL}#ig;'  > ant/${PRCELL}_antf.tcl
	@magic -noconsole -dnull ant/${PRCELL}_antf.tcl > ant/${PRCELL}_antf.log ${RDIR}
	../tech/script/checkant ant/${PRCELL}_antf.log

#--------------------------------------------------------------------------------------
#- Run parasitic extraction
#--------------------------------------------------------------------------------------
#- Same idea as LVS_NETGEN_TCL above: when the design has a digital block
#- described only as an empty placeholder subckt in cdl (RTL, not schematic
#- capture), reading in the gate-level verilog netlist fills in the real
#- devices so the parasitic-extraction LVS check can match.
define LPE_NETGEN_TCL
set layout [readnet spice lpe/${PRCELL}_lpe_noc.spi]
set source [readnet spice cdl/${PRCELL}.spice]
readnet spice ${PDKPATH}/libs.ref/sky130_fd_sc_hd/spice/sky130_fd_sc_hd.spice $$source
readnet verilog ${VERILOG_FILE} $$source
lvs "$$layout ${PRCELL}" "$$source ${PRCELL}" ${NETGENSETUP} lpe/${PRCELL}_lvs.log > lpe/${PRCELL}_netgen_lvs.log
endef
export LPE_NETGEN_TCL

lpe: xsch
	test -d lpe || mkdir lpe
	-rm lpe/${PRCELL}_lpe.spi
	cat ../tech/magic/lpe.tcl |perl -pe 's#{PATH}#${LMAG}#ig;s#{CELL}#${PRCELL}#ig;'  > lpe/${PRCELL}_lpe.tcl
	magic -noconsole -dnull lpe/${PRCELL}_lpe.tcl ${RDIR} | tee lpe/${PRCELL}_magic_lpe.log
	perl -pi -e "s/_flat//ig;" lpe/${PRCELL}_lpe.spi
	../tech/script/fixlpe lpe/${PRCELL}_lpe.spi xsch/${PRCELL}.spice ${PRCELL}
#- Check LVS on the parasitic netlist to make sure it is a match
	echo "Running LVS on the extracted netlist to confirm it's the same"
	cat lpe/${PRCELL}_lpe.spi |egrep -v "^C" > lpe/${PRCELL}_lpe_noc.spi
ifdef VERILOG_FILE
	echo "$$LPE_NETGEN_TCL" > lpe/${PRCELL}_lpe_netgen.tcl
	netgen -batch source lpe/${PRCELL}_lpe_netgen.tcl
else
	netgen -batch lvs "lpe/${PRCELL}_lpe_noc.spi ${PRCELL}"  "cdl/${PRCELL}.spice ${PRCELL}" ${NETGENSETUP} lpe/${PRCELL}_lvs.log > lpe/${PRCELL}_netgen_lvs.log
endif
	cat lpe/${PRCELL}_lvs.log | ../tech/script/checklvs ${PRCELL} --short

lper: xsch
	test -d lpe || mkdir lpe
	-rm lpe/${PRCELL}_lper.spi
	cat ../tech/magic/lper.tcl |perl -pe 's#{PATH}#${LMAG}#ig;s#{CELL}#${PRCELL}#ig;'  > lpe/${PRCELL}_lper.tcl
	magic -noconsole -dnull lpe/${PRCELL}_lper.tcl ${RDIR} | tee lpe/${PRCELL}_magic_lper.log
	perl -pi -e "s/_flat//ig;" lpe/${PRCELL}_lper.spi
	../tech/script/fixlpe lpe/${PRCELL}_lper.spi xsch/${PRCELL}.spice ${PRCELL}
#- Check LVS on the parasitic netlist to make sure it is a match
	echo "Running LVS on the extracted netlist to confirm it's the same"
	cat lpe/${PRCELL}_lper.spi |egrep -v "^C" |perl -ne '$$skip=0;if(m/^R/ig){unless(m/sky130/ig){$$skip = 1;}};unless($$skip){print $$_};'|perl -pe 's/\.(n|t)\d+\s/ /ig'> lpe/${PRCELL}_lper_norc.spi
	netgen -batch lvs "lpe/${PRCELL}_lper_norc.spi ${PRCELL}"  "cdl/${PRCELL}.spice ${PRCELL}" ${NETGENSETUP} lpe/${PRCELL}_lvsr.log > lpe/${PRCELL}_netgen_lvsr.log
	cat lpe/${PRCELL}_lvsr.log | ../tech/script/checklvs ${PRCELL} --short


lpeh: xsch
	test -d lpe || mkdir lpe
	cat ../tech/magic/lpeh.tcl |perl -pe 's#{PATH}#${LMAG}#ig;s#{CELL}#${PRCELL}#ig;'  > lpe/${PRCELL}_lpe.tcl
	magic -noconsole -dnull lpe/${PRCELL}_lpe.tcl ${RDIR} | tee lpe/${PRCELL}_magic_lpe.log
	perl -pi -e "s/_flat//ig;" lpe/${PRCELL}_lpe.spi
	../tech/script/fixlpe lpe/${PRCELL}_lpe.spi xsch/${PRCELL}.spice ${PRCELL}

lvsall:
	@${foreach b, ${CELLS}, ${MAKE} -s cdl lvs CELL=$b;}

xlvsall:
	@${foreach b, ${CELLS}, ${MAKE} -s xlvs CELL=$b OPT="--short";}

xflvsall:
	@${foreach b, ${CELLS}, ${MAKE} -s xflvs CELL=$b;}

lpeall:
	@${foreach b, ${CELLS}, ${MAKE} -s lpe CELL=$b;}

drcall:
	@${foreach  b, ${CELLS}, ${MAKE} -s drc CELL=$b;}

#- klayout's deck alongside magic's, because they do not agree. magic
#- called JNWBIAS_BIPOLAR clean while klayout found 10 psdm.1 in it, and
#- that rode into every design using the bandgap unnoticed. kdrc needs a
#- gds, and it is the slower of the two, so it is its own target rather
#- than folded into `drc` -- but it belongs in anything that claims a
#- cell has been checked.
kdrcall:
	@${foreach  b, ${CELLS}, ${MAKE} -s gds kdrc CELL=$b;}

#- Rebuild the whole hierarchy, leaf first.
#-
#- `make mag` builds a cell and the subcells its own sidecar declares,
#- but not a cell it INSTANTIATES that has a sidecar of its own -- that
#- one has to be current first. MAGCELLS is that order, leaf to top, and
#- an IP with a flat hierarchy can leave it alone: it defaults to CELLS.
MAGCELLS ?= ${CELLS}

rebuild:
	@${foreach  b, ${MAGCELLS}, ${MAKE} -s mag CELL=$b;}

#- The whole thing: rebuild every cell, then check every cell. This is
#- what answers "is the design still good" after a library or tool
#- change, and it is the only way to catch drift that only shows up when
#- something below you moves.
rebuildall: rebuild checkall

#- What "checked" means for one cell. Both decks, connectivity, antenna.
#-
#- gds comes before kdrc because kdrc READS gds/${PRCELL}.gds and has no
#- dependency on it: without this, `check` runs klayout over whatever
#- gds was last written and reports a verdict on the previous layout.
#- Measured: after moving LELO_TEMP onto a local bipolar, `check` still
#- read a gds from the day before and called the cell KDRC FAIL.
check: cdl drc gds kdrc lvs ant

#- ... and for every cell the IP lists.
checkall:
	@${foreach  b, ${CELLS}, ${MAKE} -s check CELL=$b;}

clean:
	-rm -rf lvs drc lpe cdl gds *.ext *.sim *.nodes

spi:
	test -d xsch || mkdir xsch
	-xschem -q -x -b -s -n ../design/${LIB}/${CELL}.sch
	cat xsch/${CELL}.spice| ../tech/script/fixspi > ../cic/${CELL}.spi

xview:
	xschem -b  ../design/${LIB}/${CELL}.sch &


lview:
	magic ../design/${LIB}/${CELL}.mag &

fixmag:
	python3 ../tech/py/fixmag.py ../design/${LIB}/${CELL}.mag

readonly:
	chmod a-w ../design/${LIB}/*.mag
	chmod a-w ../design/${LIB}/*.sch

writable:
	chmod a+w ../design/${LIB}/*.mag
	chmod a+w ../design/${LIB}/*.sch
	chmod a+w ../design/${LIB}/*.sym


DATE = $(shell date "+%Y-%m-%d_%H%M")

TAPEOUT=../tapeout
# Fast pre-flight validation. Runs first so a missing tapeout dir aborts the
# delivery *before* the multi-minute lvs/drc/ant checks. deps2tapeout pins the
# exact dependency SHAs and lists any uncommitted files as a warning (pass
# DEPS_OPT=--fail-on-dirty to hard-fail on a dirty tree).
preflight:
	@test -d ${TAPEOUT} || { echo "ERROR: no ${TAPEOUT} dir. Add the tapeout submodule."; exit 1; }
	@test -d ${TAPEOUT}/ip || mkdir -p ${TAPEOUT}/ip
	python3 ../tech/py/deps2tapeout.py --ip-root .. --out ${TAPEOUT}/ip/config.yaml ${DEPS_OPT}

deliver: preflight cdl gds lvs drc kdrc ant
	-${MAKE} lpe LIB=${LIB} CELL=${CELL}
	@test -d ${TAPEOUT}/gds || mkdir ${TAPEOUT}/gds
	@test -d ${TAPEOUT}/lef || mkdir ${TAPEOUT}/lef
	@test -d ${TAPEOUT}/spi || mkdir ${TAPEOUT}/spi
	-cp ${TAPEOUT}/gds/${CELL}.gds ${TAPEOUT}/gds/${DATE}_${CELL}.gds
	@test -d ${TAPEOUT}/reports || mkdir ${TAPEOUT}/reports
	cp ant/${CELL}_ant.log ${TAPEOUT}/reports/ant.log
	cp drc/${CELL}_drc.log ${TAPEOUT}/reports/drc.log
	cp lvs/${CELL}_lvs.log ${TAPEOUT}/reports/lvs.log
	-cp lpe/${CELL}_lpe.spi ${TAPEOUT}/spi
	cp xsch/${CELL}.spice ${TAPEOUT}/spi
	-cp lpe/${CELL}_lvs.log ${TAPEOUT}/reports/lpe_lvs.log
	cat ../tech/magic/deliver.tcl|perl -pe 's#{LIB}#${LIB}#ig;s#{CELL}#${CELL}#ig;' > deliver.tcl
	magic -noconsole -dnull deliver.tcl
	#- a p-well is not in the GDS, and Tiny Tapeout does not take a pin on it
	perl -0pi -e 's/^ +LAYER pwell ;\n(?: +RECT [^\n]*\n)+//mg' ${TAPEOUT}/lef/${CELL}.lef
	cp gds/${CELL}.gds ${TAPEOUT}/gds/${CELL}.gds
	@test -d ${TAPEOUT}/docs || mkdir ${TAPEOUT}/docs
	python3 ../tech/py/readme2tapeout.py --readme ../README.md --out ${TAPEOUT}/docs/info.md
	pandoc -s --embed-resources --metadata title="${CELL}" ${TAPEOUT}/docs/info.md -o ${TAPEOUT}/docs/info.html

precheck:
	bash ../tech/make/tt_precheck.sh ${CELL} ${TAPEOUT}

ttpins:
	../tech/script/checkttpins ${LMAG}/${CELL}.mag
