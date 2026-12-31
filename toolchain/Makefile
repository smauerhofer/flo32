# The flo32 toolchain: assembler (flo32as), librarian (flo32ar), linker (flo32ld),
# boot image maker (flo32img), SD card reader, backup and restore (flo32card).
# Needs the .NET 10 SDK (it comes with Visual Studio 2026).

CONFIG ?= Release
RID ?= win-x64

all: build

build:
	dotnet build Flo32.Toolchain.slnx -c $(CONFIG)

test:
	dotnet test Flo32.Toolchain.slnx -c $(CONFIG)

# the five tools as executables in bin/
publish:
	dotnet publish src/Flo32.Assembler -c $(CONFIG) -r $(RID) --self-contained false -o bin
	dotnet publish src/Flo32.Librarian -c $(CONFIG) -r $(RID) --self-contained false -o bin
	dotnet publish src/Flo32.Linker    -c $(CONFIG) -r $(RID) --self-contained false -o bin
	dotnet publish src/Flo32.Image     -c $(CONFIG) -r $(RID) --self-contained false -o bin
	dotnet publish src/Flo32.Card      -c $(CONFIG) -r $(RID) --self-contained false -o bin

example: publish
	$(MAKE) -C examples/hello -f Makefile.txt

clean:
	dotnet clean Flo32.Toolchain.slnx
	rm -rf bin
	$(MAKE) -C examples/hello -f Makefile.txt clean

.PHONY: all build test publish example clean
