package app.skylark.wallet.ui.home

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import app.skylark.wallet.R
import app.skylark.wallet.domain.model.MemoNormalizer
import app.skylark.wallet.domain.usecase.RegisterVouchersUseCase
import app.skylark.wallet.ui.common.Format
import app.skylark.wallet.ui.common.KeyboardBottomSheet
import kotlinx.coroutines.launch

/**
 * テキスト共有・複数貼り付けから抽出したご優待番号を確認し、一括登録するシート。
 */
@Composable
fun BatchAddSheet(
    preview: HomeViewModel.BatchPreview,
    onDismiss: () -> Unit,
    onRegister: suspend (codes: List<String>, memo: String) -> RegisterVouchersUseCase.BatchResult,
    onRegistered: (voucherIds: List<String>, startRefresh: Boolean) -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    var selected by remember(preview) { mutableStateOf(preview.candidates.toSet()) }
    var memo by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }

    val allSelected = selected.size == preview.candidates.size && preview.candidates.isNotEmpty()
    val canSubmit = selected.isNotEmpty() && !busy

    fun submit(startRefresh: Boolean) {
        if (!canSubmit) return
        val ordered = preview.candidates.filter { it in selected }
        busy = true
        scope.launch {
            val result = onRegister(ordered, memo)
            busy = false
            onRegistered(result.registered.map { it.id }, startRefresh)
        }
    }

    KeyboardBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp)
                .padding(bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(stringResource(R.string.batch_add_title), style = MaterialTheme.typography.titleLarge)
            Text(
                stringResource(R.string.batch_add_description),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (preview.duplicateCount > 0) {
                Text(
                    stringResource(R.string.batch_add_duplicate_notice, preview.duplicateCount),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(
                    stringResource(R.string.batch_add_selected_count, selected.size, preview.candidates.size),
                    style = MaterialTheme.typography.labelLarge,
                    modifier = Modifier.weight(1f),
                )
                TextButton(
                    onClick = {
                        selected = if (allSelected) emptySet() else preview.candidates.toSet()
                    },
                    enabled = !busy,
                ) {
                    Text(
                        stringResource(
                            if (allSelected) R.string.batch_add_deselect_all else R.string.batch_add_select_all,
                        ),
                    )
                }
            }

            HorizontalDivider()
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 240.dp),
            ) {
                items(preview.candidates, key = { it }) { code ->
                    val checked = code in selected
                    val toggle = {
                        if (!busy) {
                            selected = if (checked) selected - code else selected + code
                        }
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(onClick = toggle)
                            .padding(vertical = 4.dp),
                    ) {
                        Checkbox(checked = checked, onCheckedChange = { toggle() }, enabled = !busy)
                        Spacer(Modifier.width(8.dp))
                        Text(
                            Format.code(code),
                            style = MaterialTheme.typography.titleMedium.copy(fontFamily = FontFamily.Monospace),
                        )
                    }
                }
            }
            HorizontalDivider()

            OutlinedTextField(
                value = memo,
                onValueChange = { memo = MemoNormalizer.sanitizeInput(it) },
                label = { Text(stringResource(R.string.batch_add_memo_label)) },
                singleLine = true,
                enabled = !busy,
                modifier = Modifier.fillMaxWidth(),
            )

            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                TextButton(onClick = onDismiss, enabled = !busy) {
                    Text(stringResource(R.string.cancel))
                }
                OutlinedButton(onClick = { submit(startRefresh = false) }, enabled = canSubmit) {
                    Text(stringResource(R.string.batch_add_register_only))
                }
                Button(onClick = { submit(startRefresh = true) }, enabled = canSubmit) {
                    Text(stringResource(R.string.batch_add_register_and_refresh, selected.size))
                }
            }
        }
    }
}
