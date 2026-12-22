#include <iostream>
#include <fstream>
#include <string>
#include <list>
#include <stack>
#include <queue>
#include <map>
#include <set>
#include <functional>
#include <chrono>

#include "loader.hpp"
#include "../common/iotool.hpp"

using namespace std;
using namespace loader;

using CLI = iotools::Terminal::TerminalIO<int>;

// command-line flags (value = bit in the parsed flag set)
enum LoadFlag {
	FLAG_OUTPUT,
	FLAG_ORG,
	FLAG_DISK,
	FLAG_BIG,
	FLAG_LITTLE,
	FLAG_VERBOSE,
	FLAG_HELP,
	FLAG_HELP_LONG
};

int main(int argc, char* argv[]) {
	iotools::setDirectory();

	CLI terminal;
	terminal.setup({
		{ "-o",      FLAG_OUTPUT,    true,  {}, "output binary (default: a.out)" },
		{ "-org",    FLAG_ORG,       true,  {}, "number of zero bytes before the first image (default 0)" },
		{ "-disk",   FLAG_DISK,      false, {}, "write a disk image: 512 byte blocks, each after its 4 byte block number" },
		{ "-big",    FLAG_BIG,       false, {}, "write the header words big-endian" },
		{ "-little", FLAG_LITTLE,    false, {}, "write the header words little-endian (default)" },
		{ "-v",      FLAG_VERBOSE,   false, {}, "print a summary of the load" },
		{ "-h",      FLAG_HELP,      false, {}, "show this help" },
		{ "-help",   FLAG_HELP_LONG, false, {}, "show this help" },
	}, -1, { ' ', '\t' }, iotools::executable + " <boot-image> [images] ...  [-o <output file>] [flags]");

	iotools::u64 flags;
	std::vector<std::string> inputFiles;
	if (!terminal.parse(flags, inputFiles, argc, argv))
		return terminal.printParseError();
	if (CLI::has(flags, FLAG_HELP) || CLI::has(flags, FLAG_HELP_LONG))
		return terminal.printHelp();
	if (inputFiles.empty())
		return iotools::Terminal::usageError(iotools::Terminal::noInput(), terminal.usage());

	std::string outputFile = terminal.value(FLAG_OUTPUT, "a.out");
	if (CLI::has(flags, FLAG_ORG)) {
		iotools::u32 org;
		if (!iotools::Terminal::parseNumber(terminal.value(FLAG_ORG), org))
			return iotools::Terminal::usageError(iotools::Terminal::invalidValue("-org", terminal.value(FLAG_ORG)), terminal.usage());
		loader::origin = (int)org;
	}
	if (CLI::has(flags, FLAG_BIG) && CLI::has(flags, FLAG_LITTLE))
		return iotools::Terminal::usageError("-big and -little cannot be used together", terminal.usage());
	loader::bigEndian = CLI::has(flags, FLAG_BIG);
	loader::disk = CLI::has(flags, FLAG_DISK);

	std::vector<Image> images;
	for (auto it = inputFiles.cbegin(); it != inputFiles.cend(); ++it) {
		std::vector<u8> buff;
		if (!iotools::readBinaryFile(*it, buff)) {
			iotools::Terminal::printError(iotools::Terminal::readFailed(*it));
			return iotools::Terminal::EXIT_FAIL;
		}
		Image image;
		if (!image.loadRaw(buff)) {
			iotools::Terminal::printError("'" + *it + "' is not a linked image with a {start, length} header");
			return iotools::Terminal::EXIT_FAIL;
		}
		// program bytes are copied as they are, so they must already be in the output order
		format_data::Endian expected = loader::bigEndian ? format_data::Endian::BIG : format_data::Endian::LITTLE;
		if (image.endian != expected) {
			iotools::Terminal::printError("image '" + *it + "' is " + (image.endian == format_data::Endian::BIG ? "big" : "little")
				+ "-endian, loading " + (loader::bigEndian ? "big" : "little") + "-endian (use " + (loader::bigEndian ? "-little" : "-big") + ")");
			return iotools::Terminal::EXIT_FAIL;
		}
		images.push_back(image);
	}

	std::vector<u8> binary;
	if (!load(binary, images)) {
		iotools::Terminal::printError("load failed");
		return iotools::Terminal::EXIT_FAIL;
	}

	if (!iotools::writeBinaryFile(outputFile, binary)) {
		iotools::Terminal::printError(iotools::Terminal::writeFailed(outputFile));
		return iotools::Terminal::EXIT_FAIL;
	}

	if (CLI::has(flags, FLAG_VERBOSE))
		iotools::Terminal::printDiagnostic("loaded " + std::to_string(images.size()) + " image(s) -> " + std::to_string(binary.size()) + " bytes -> " + outputFile);

	return iotools::Terminal::EXIT_OK;
}
