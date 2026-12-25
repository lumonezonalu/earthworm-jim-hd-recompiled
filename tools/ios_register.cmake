# ReXGlue 0.12 emits one enormous function. Keep each registration in order
# but avoid compiling 190k virtual calls in one basic block on AppleClang.
set(_reg "${GENERATED}/earthworm_jim_hd_register.cpp")
file(READ "${_reg}" _source)
if(_source MATCHES "struct RegistrationEntry")
  return()
endif()
string(FIND "${_source}" "  registrar->SetFunction(" _start)
if(_start LESS 0)
  message(FATAL_ERROR "Unexpected ReXGlue registration source")
endif()
string(SUBSTRING "${_source}" 0 ${_start} _head)
string(SUBSTRING "${_source}" ${_start} -1 _calls)
string(REGEX REPLACE "[ \t\r\n]*}[ \t\r\n]*$" "" _calls "${_calls}")
string(REGEX REPLACE "registrar->SetFunction\\((0x[0-9a-fA-F]+), ([a-zA-Z_][a-zA-Z_0-9]*)\\);" "{\\1, \\2}," _entries "${_calls}")
if(_entries MATCHES "SetFunction")
  message(FATAL_ERROR "Unsupported ReXGlue registration statement")
endif()
file(WRITE "${_reg}" "${_head}  static const struct RegistrationEntry { uint32_t address; ::PPCFunc* fn; } entries[] = {
${_entries}
  };
  for (const auto& entry : entries) registrar->SetFunction(entry.address, entry.fn);
}
")
