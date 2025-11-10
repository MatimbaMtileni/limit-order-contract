module Main where

import LimitOrder.Types
import LimitOrder.Validator
import LimitOrder.Helpers

main :: IO ()
main = do
    putStrLn "Plutus Limit Order Contract"
    putStrLn "==========================="
    
    -- Example usage
    let params = OrderParams 
            { opFeeRecipient = "fee_recipient"
            , opMinOrderValue = 2000000
            , opMaxFeeBps = 100  
            }
    
    let exampleOrder = createOrderDatum 
            "order_owner"
            (AssetClass (adaSymbol, adaToken))  
            (AssetClass (tokenSymbol, tokenName))  
            Buy
            100 1  
            10000000  
            GTC
            Nothing
            True
            10 
            "fee_recipient"
    
    putStrLn $ "Order Owner: " ++ show (odOwner exampleOrder)
    putStrLn $ "Side: " ++ show (odSide exampleOrder)
    putStrLn $ "Quantity: " ++ show (odQuantity exampleOrder)
    putStrLn $ "Remaining: " ++ show (odRemaining exampleOrder)
    putStrLn $ "Price: " ++ show (odLimitNum exampleOrder) ++ "/" ++ show (odLimitDen exampleOrder)
    putStrLn $ "Time in Force: " ++ show (odTimeInForce exampleOrder)
    putStrLn $ "Partial Fill: " ++ show (odPartialFill exampleOrder)
    putStrLn $ "Fee: " ++ show (odFeeBps exampleOrder) ++ " bps"

  where
    tokenSymbol = "a8ff"
    tokenName = "TEST"