<div align="center">

<h1>rvdbg</h1>

<a href="https://github.com/OpenXiRang/xrspec"><img alt="spec" src="https://img.shields.io/badge/spec-v0.3-2E3440?style=flat-square"></a>
<img alt="lang" src="https://img.shields.io/badge/lang-BSV+BH-4C6A92?style=flat-square">
<a href="LICENSE-MIT"><img alt="MIT" src="https://img.shields.io/badge/MIT-5E81AC?style=flat-square"></a>
<a href="LICENSE-APACHE"><img alt="Apache-2.0" src="https://img.shields.io/badge/Apache--2.0-6D8CB5?style=flat-square"></a>
<a href="LICENSE-MULAN"><img alt="MulanPSL-2.0" src="https://img.shields.io/badge/MulanPSL--2.0-8FC6D6?style=flat-square"></a>

<sub>A Debug Module with a JTAG Debug Transport Module for one RISC-V hart.</sub>

</div>

<hr>

<h3>Configuration</h3>

<div align="center">
<table>
<tr><th align="center" valign="middle"><small>Knob</small></th><th align="center" valign="middle"><small>Default</small></th><th align="center" valign="middle"><small>Type / Domain</small></th><th align="center" valign="middle"><small>Description</small></th></tr>
<tr><td align="center" valign="middle"><small><code>bank</code></small></td><td align="center" valign="middle"><small><code>0</code></small></td><td align="center" valign="middle"><small><code>[0, 127]</code></small></td><td align="center" valign="middle"><small>Parameter bank</small></td></tr>
<tr><td align="center" valign="middle"><small><code>maker</code></small></td><td align="center" valign="middle"><small><code>0</code></small></td><td align="center" valign="middle"><small><code>[0, 126]</code></small></td><td align="center" valign="middle"><small>Parameter maker</small></td></tr>
<tr><td align="center" valign="middle"><small><code>part</code></small></td><td align="center" valign="middle"><small><code>0</code></small></td><td align="center" valign="middle"><small><code>[0, 65535]</code></small></td><td align="center" valign="middle"><small>Parameter part</small></td></tr>
<tr><td align="center" valign="middle"><small><code>rev</code></small></td><td align="center" valign="middle"><small><code>0</code></small></td><td align="center" valign="middle"><small><code>[0, 15]</code></small></td><td align="center" valign="middle"><small>Parameter rev</small></td></tr>
</table>
</div>

<hr>

<h3>Usage</h3>

```console
$ ran lint rvdbg
$ ran test rvdbg
$ ran export rvdbg -f rdl
```

<hr>

<h3>License</h3>

Licensed under [MIT](LICENSE-MIT), [Apache-2.0](LICENSE-APACHE), or [MulanPSL-2.0](LICENSE-MULAN).
