package app.skylark.wallet.ui.home

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import app.skylark.wallet.R
import app.skylark.wallet.domain.model.MemoNormalizer
import app.skylark.wallet.ui.common.Format
import app.skylark.wallet.ui.common.KeyboardBottomSheet

/**
 * テキスト共有・複数貼り付けから抽出したご優待番号を確認し、一括登録するシート。
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun BatchAddSheet(
    preview: BatchImportViewModel.Preview,
    onSelectionChange: (Set<String>) -> Unit,
    onDismiss: () -> Unit,
    onMemoChange: (String) -> Unit,
    onRegister: (startRefresh: Boolean) -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val selected = preview.selected
    val busy = preview.registering

    val allSelected = selected.size == preview.candidates.size && preview.candidates.isNotEmpty()
    val canSubmit = selected.isNotEmpty() && !busy

    // 番号を全桁で並べるので、スクリーンショットや「最近使ったアプリ」に写らないようにする
    KeyboardBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState, secure = true) {
        // キーボードを出している間は一覧を縮め、メモ欄とボタンが隠れないようにする
        val listMaxHeight = if (WindowInsets.isImeVisible) 96.dp else 240.dp
        Column(
            modifier = Modifier
                .fillMaxWidth()
                // 横向きなど高さが足りない画面でもボタンまで届くようにする
                .verticalScroll(rememberScrollState())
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
            if (preview.omittedCount > 0) {
                Text(
                    stringResource(R.string.batch_add_omitted_notice, preview.candidates.size, preview.omittedCount),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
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
                        onSelectionChange(if (allSelected) emptySet() else preview.candidates.toSet())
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
                    .heightIn(max = listMaxHeight),
            ) {
                items(preview.candidates, key = { it }) { code ->
                    val checked = code in selected
                    val toggle = {
                        if (!busy) {
                            onSelectionChange(if (checked) selected - code else selected + code)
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
                value = preview.memo,
                onValueChange = { onMemoChange(MemoNormalizer.sanitizeInput(it)) },
                label = { Text(stringResource(R.string.batch_add_memo_label)) },
                singleLine = true,
                enabled = !busy,
                modifier = Modifier.fillMaxWidth(),
            )

            if (preview.failed) {
                Text(
                    stringResource(R.string.batch_add_error_failed),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.error,
                )
            }

            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                TextButton(onClick = onDismiss, enabled = !busy) {
                    Text(stringResource(R.string.cancel))
                }
                OutlinedButton(onClick = { onRegister(false) }, enabled = canSubmit) {
                    Text(stringResource(R.string.batch_add_register_only))
                }
                Button(onClick = { onRegister(true) }, enabled = canSubmit) {
                    Text(stringResource(R.string.batch_add_register_and_refresh, selected.size))
                }
            }
        }
    }
}
