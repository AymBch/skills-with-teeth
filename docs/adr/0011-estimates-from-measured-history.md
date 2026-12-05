# 0011: Estimates come from measured history, not a fixed speed-up factor

2026-12-04. Status: accepted.

Agents estimate software work in human weeks and months, because that is what their training data says, while an agent often does the same work in hours. The simple fix is a fixed rule such as "divide the human estimate by 10". We rejected it because the divisor is itself a guess: it differs by task, stack and model, and nothing ever corrects it. We decided that the estimate skill keeps a record of each past estimate next to the real time taken, read from session timestamps, and builds new estimates from that record. Human and Wait tasks have no session timestamps, so the same rule applies through named sources: times the user logged, a quote, an official delay. A number with no source is shown as a guess. The cost is that a new install has no history and must start from stated defaults, and the record format becomes a public interface that must stay readable across versions.
